using Npgsql;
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

public partial class Program { }
