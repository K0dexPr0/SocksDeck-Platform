using Npgsql;
using System.Security.Cryptography;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;
using SocksDeck.Api.Inventory;
using SocksDeck.Api.Operations;
using SocksDeck.Api.Security;
using SocksDeck.Api.Tenancy;
using SocksDeck.Api.Nodes;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:5080");
builder.Services.AddSingleton<HostInventoryService>();
builder.Services.AddSocksDeckPostgresPersistence(builder.Configuration);
builder.Services.AddSocksDeckAuthentication(builder.Configuration);
builder.Services.AddSocksDeckTenantAuthorization();
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("agent-enrollment", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 5,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
});

var app = builder.Build();
var authentication = app.Services.GetRequiredService<AuthenticationConfigurationStatus>();
var persistence = app.Services.GetRequiredService<PostgresPersistenceStatus>();

if (authentication.Configured)
{
    app.UseAuthentication();
    if (persistence.Configured)
        app.UseMiddleware<TenantContextMiddleware>();
    app.UseAuthorization();
}
app.UseRateLimiter();

app.MapGet("/health/live", () => Results.Ok(new
{
    status = "ok",
    service = "socksdeck-control-api",
    stage = "1-foundation"
})).WithName("Liveness").WithTags("Health").AllowAnonymous();

app.MapGet("/health/ready", async Task<IResult> (IServiceProvider services, CancellationToken cancellationToken) =>
{
    var status = services.GetRequiredService<PostgresPersistenceStatus>();
    if (!status.Configured)
        return Results.Json(new { status = "not_ready", reason = "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable);

    try
    {
        var dataSource = services.GetRequiredService<NpgsqlDataSource>();
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var schemaReady = await PostgresSchemaReadiness.IsReadyAsync(connection, cancellationToken);
        if (!schemaReady)
            return Results.Json(new { status = "not_ready", reason = "database_schema_not_ready" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        return Results.Ok(new { status = "ready", database = "reachable", schema = "ready" });
    }
    catch (Exception) when (!cancellationToken.IsCancellationRequested)
    {
        return Results.Json(new { status = "not_ready", reason = "database_unavailable" },
            statusCode: StatusCodes.Status503ServiceUnavailable);
    }
}).WithName("Readiness").WithTags("Health").AllowAnonymous();

if (authentication.Configured)
{
    app.MapGet("/api/v1/host/inventory", async (HostInventoryService inventory, CancellationToken cancellationToken) =>
        Results.Ok(await inventory.CollectAsync(cancellationToken)))
        .WithName("GetHostInventory").WithTags("Host")
        .RequireAuthorization(SocksDeckAuthenticationExtensions.PlatformHostReadPolicyName);
}
else
{
    app.MapGet("/api/v1/host/inventory", () =>
        Results.Json(new { status = "unavailable", reason = "authentication_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .WithName("GetHostInventoryUnavailable").WithTags("Host").AllowAnonymous();
}

if (persistence.Configured)
{
    app.MapPost("/api/v1/agent/enroll", async (
        AgentEnrollmentRequest request,
        AgentEnrollmentService enrollment,
        HttpContext httpContext,
        CancellationToken cancellationToken) =>
    {
        httpContext.Response.Headers["Cache-Control"] = "no-store";
        httpContext.Response.Headers["Pragma"] = "no-cache";

        if (!TryDecodeEnrollmentToken(request.Token, out var tokenBytes) ||
            !IsValidNodeName(request.NodeName) ||
            request.Platform is not ("linux" or "windows") ||
            request.Architecture is not ("x64" or "arm64" or "unknown") ||
            string.IsNullOrWhiteSpace(request.AgentVersion) ||
            request.AgentVersion.Length > 64 ||
            request.AgentVersion.Any(char.IsControl) ||
            !TryImportP256PublicKey(request.PublicKeySpki, out var publicKeySpki))
        {
            return Results.BadRequest(new { error = "invalid_agent_enrollment_request" });
        }

        var tokenHash = SHA256.HashData(tokenBytes);
        var keyFingerprint = Convert.ToHexString(SHA256.HashData(publicKeySpki)).ToLowerInvariant();

        try
        {
            var result = await enrollment.EnrollAsync(
                tokenHash, request.NodeName, request.Platform, request.Architecture,
                request.AgentVersion, publicKeySpki, keyFingerprint, cancellationToken);

            if (result is null)
                return Results.Json(new { error = "invalid_or_expired_enrollment_token" }, statusCode: StatusCodes.Status401Unauthorized);

            return Results.Ok(new
            {
                nodeId = result.NodeId,
                status = "pending",
                message = "Enrollment accepted. Agent authentication and heartbeat are the next protocol stage."
            });
        }
        catch (AgentEnrollmentConflictException)
        {
            return Results.Conflict(new { error = "agent_enrollment_conflict" });
        }
        catch (System.Data.Common.DbException) 
        {
            return Results.Json(new { error = "agent_enrollment_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "agent_enrollment_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .AllowAnonymous()
    .RequireRateLimiting("agent-enrollment")
    .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(16 * 1024))
    .WithName("EnrollAgentNode").WithTags("Agent");
}
else
{
    app.MapPost("/api/v1/agent/enroll", () =>
        Results.Json(new { status = "unavailable", reason = "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .AllowAnonymous()
        .RequireRateLimiting("agent-enrollment")
        .WithName("EnrollAgentNodeUnavailable").WithTags("Agent");
}

if (authentication.Configured && persistence.Configured)
{
    var tenantApi = app.MapGroup("/api/v1/tenant")
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ReadPolicyName);

    tenantApi.MapGet("/context", (TenantRequestContext tenant) => Results.Ok(new
    {
        tenantId = tenant.Membership.TenantId,
        slug = tenant.Membership.Slug,
        displayName = tenant.Membership.DisplayName,
        role = tenant.Membership.Role
    }))
    .WithName("GetCurrentTenantContext").WithTags("Tenant");

    tenantApi.MapGet("/nodes", async (
        TenantRequestContext tenant,
        PostgresNodeInventoryStore nodes,
        CancellationToken cancellationToken) =>
        Results.Ok(await nodes.ListAsync(tenant.DatabaseSession, cancellationToken)))
        .WithName("ListTenantNodes").WithTags("Nodes");

    tenantApi.MapPost("/nodes/enrollment-tokens", async (
        CreateNodeEnrollmentTokenRequest request,
        TenantRequestContext tenant,
        NodeEnrollmentTokenService enrollmentTokens,
        System.Security.Claims.ClaimsPrincipal principal,
        HttpContext httpContext,
        CancellationToken cancellationToken) =>
    {
        httpContext.Response.Headers["Cache-Control"] = "no-store";
        httpContext.Response.Headers["Pragma"] = "no-cache";

        var issuer = principal.FindFirst("iss")?.Value;
        var subject = principal.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
            return Results.Unauthorized();

        try
        {
            var issued = await enrollmentTokens.IssueAsync(
                tenant.DatabaseSession, issuer, subject,
                request.NodeName, request.LifetimeMinutes, cancellationToken);
            await tenant.DatabaseSession.CommitAsync(cancellationToken);
            return Results.Ok(new
            {
                enrollmentId = issued.EnrollmentId,
                nodeName = issued.NodeName,
                token = issued.Token,
                expiresAt = issued.ExpiresAt,
                oneTime = true,
                warning = "Copy this token now. It cannot be retrieved again."
            });
        }
        catch (NodeEnrollmentConflictException)
        {
            return Results.Conflict(new { error = "node_enrollment_conflict" });
        }
        catch (ArgumentException)
        {
            return Results.BadRequest(new { error = "invalid_enrollment_request" });
        }
    })
    .WithName("CreateNodeEnrollmentToken").WithTags("Nodes")
    .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName);
}
else
{
    app.MapGet("/api/v1/tenant/context", () =>
        Results.Json(new { status = "unavailable", reason = !authentication.Configured
            ? "authentication_not_configured" : "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .WithName("GetTenantContextUnavailable").WithTags("Tenant").AllowAnonymous();
}

app.Run();

static bool TryDecodeEnrollmentToken(string token, out byte[] tokenBytes)
{
    tokenBytes = [];
    if (string.IsNullOrWhiteSpace(token) || token.Length != 43 ||
        token.Any(character => !char.IsAsciiLetterOrDigit(character) && character is not '-' and not '_'))
        return false;

    var base64 = token.Replace('-', '+').Replace('_', '/');
    base64 += new string('=', (4 - base64.Length % 4) % 4);
    try
    {
        tokenBytes = Convert.FromBase64String(base64);
        return tokenBytes.Length == 32;
    }
    catch (FormatException)
    {
        tokenBytes = [];
        return false;
    }
}

static bool IsValidNodeName(string nodeName) =>
    !string.IsNullOrWhiteSpace(nodeName) &&
    nodeName.Length <= 128 &&
    char.IsAsciiLetterOrDigit(nodeName[0]) &&
    nodeName.All(character =>
        char.IsAsciiLetterOrDigit(character) || character is '-' or '_' or '.');

static bool TryImportP256PublicKey(string encodedKey, out byte[] publicKeySpki)
{
    publicKeySpki = [];
    if (string.IsNullOrWhiteSpace(encodedKey) || encodedKey.Length > 2048)
        return false;

    try
    {
        var candidate = Convert.FromBase64String(encodedKey);
        if (candidate.Length is < 64 or > 512)
            return false;

        using var ecdsa = ECDsa.Create();
        ecdsa.ImportSubjectPublicKeyInfo(candidate, out var bytesRead);
        var curveOid = ecdsa.ExportParameters(false).Curve.Oid.Value;
        if (bytesRead != candidate.Length || ecdsa.KeySize != 256 ||
            curveOid != "1.2.840.10045.3.1.7")
            return false;

        publicKeySpki = candidate;
        return true;
    }
    catch (FormatException)
    {
        return false;
    }
    catch (CryptographicException)
    {
        return false;
    }
}

public partial class Program { }
