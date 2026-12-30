using Npgsql;
using System.Security.Cryptography;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.DataProtection;
using System.Net;
using SocksDeck.Api.Inventory;
using SocksDeck.Api.Operations;
using SocksDeck.Api.Security;
using SocksDeck.Api.Tenancy;
using SocksDeck.Api.Nodes;
using Microsoft.AspNetCore.Identity;

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:5080");
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor |
        ForwardedHeaders.XForwardedProto | ForwardedHeaders.XForwardedHost;
    options.KnownProxies.Add(IPAddress.Loopback);
    options.KnownProxies.Add(IPAddress.IPv6Loopback);
    options.ForwardLimit = 1;
});
builder.Services.AddSingleton<HostInventoryService>();
builder.Services.AddScoped<AgentCommandService>();
builder.Services.AddScoped<AgentCommandQueueStore>();
builder.Services.AddSocksDeckPostgresPersistence(builder.Configuration);
builder.Services.AddSocksDeckAuthentication(builder.Configuration);
var dataProtection = builder.Services.AddDataProtection()
    .SetApplicationName("SocksDeck");
var dataProtectionKeysDirectory = builder.Configuration["SocksDeck:DataProtection:KeysDirectory"];
if (!string.IsNullOrWhiteSpace(dataProtectionKeysDirectory))
{
    dataProtection.PersistKeysToFileSystem(new DirectoryInfo(dataProtectionKeysDirectory));
}
builder.Services.AddSocksDeckTenantAuthorization();
var allowHttpCookies =
    string.Equals(builder.Configuration[SocksDeckAuthenticationExtensions.AllowHttpKey]?.Trim(),
        "true", StringComparison.OrdinalIgnoreCase) ||
    string.Equals(builder.Configuration[SocksDeckAuthenticationExtensions.AllowHttpKey]?.Trim(),
        "1", StringComparison.Ordinal);
builder.Services.AddAntiforgery(options =>
{
    options.HeaderName = "X-SocksDeck-CSRF";
    options.Cookie.Name = allowHttpCookies
        ? "SocksDeck.AntiForgery"
        : "__Host-SocksDeck.AntiForgery";
    options.Cookie.Path = "/";
    options.Cookie.Domain = null;
    options.Cookie.HttpOnly = true;
    options.Cookie.SecurePolicy = allowHttpCookies
        ? CookieSecurePolicy.SameAsRequest
        : CookieSecurePolicy.Always;
    options.Cookie.SameSite = SameSiteMode.Strict;
});
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("local-auth", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(10),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("host-operations", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 30,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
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
    options.AddPolicy("agent-heartbeat", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 300,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));

    options.AddPolicy("agent-command", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 120,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));

    options.AddPolicy("agent-telemetry", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            context.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 300,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
});

var app = builder.Build();
var authentication = app.Services.GetRequiredService<AuthenticationConfigurationStatus>();
var persistence = app.Services.GetRequiredService<PostgresPersistenceStatus>();

if (args.Contains("--reset-local-password", StringComparer.Ordinal))
{
    if (!persistence.Configured)
    {
        Console.Error.WriteLine("error=database_not_configured");
        Environment.Exit(2);
    }

    var newPassword = await Console.In.ReadLineAsync();
    if (!LocalAuthenticationInputValidator.IsPasswordAcceptable(newPassword))
    {
        Console.Error.WriteLine("error=password_must_be_12_to_128_chars");
        Environment.Exit(2);
    }

    var passwordHasher = app.Services.GetRequiredService<IPasswordHasher<LocalPasswordSubject>>();
    var passwordHash = passwordHasher.HashPassword(
        new LocalPasswordSubject(Guid.Empty), newPassword!);
    var dataSource = app.Services.GetRequiredService<NpgsqlDataSource>();
    await using (var connection = await dataSource.OpenConnectionAsync())
    await using (var command = connection.CreateCommand())
    {
        command.CommandText = """
            UPDATE socksdeck_local_accounts
               SET password_hash = @password_hash,
                   security_stamp = gen_random_uuid(),
                   access_failed_count = 0,
                   lockout_end_at = NULL,
                   updated_at = now()
             WHERE account_id = (
                 SELECT owner_account_id
                   FROM socksdeck_local_auth_bootstrap
                  WHERE singleton = TRUE);
            """;
        var parameter = command.CreateParameter();
        parameter.ParameterName = "password_hash";
        parameter.Value = passwordHash;
        command.Parameters.Add(parameter);
        var updated = await command.ExecuteNonQueryAsync();
        if (updated != 1)
        {
            Console.Error.WriteLine("error=owner_account_not_found");
            Environment.Exit(1);
        }
    }
    Console.WriteLine("password_reset=true");
    Environment.Exit(0);
}

var configuredAuthority = builder.Configuration["SocksDeck:Authentication:Authority"];
app.UseForwardedHeaders();

var identityOrigin = Uri.TryCreate(configuredAuthority, UriKind.Absolute, out var identityUri) &&
    identityUri.Scheme == Uri.UriSchemeHttps
        ? identityUri.GetLeftPart(UriPartial.Authority)
        : null;

app.Use(async (context, next) =>
{
    context.Response.Headers["X-Content-Type-Options"] = "nosniff";
    context.Response.Headers["X-Frame-Options"] = "DENY";
    context.Response.Headers["Referrer-Policy"] = "no-referrer";
    context.Response.Headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
    context.Response.Headers["Cross-Origin-Opener-Policy"] = "same-origin";
    var connectSources = identityOrigin is null ? "'self'" : "'self' " + identityOrigin;
    context.Response.Headers["Content-Security-Policy"] =
        "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
        "connect-src " + connectSources + "; form-action 'self'; base-uri 'self'; " +
        "frame-ancestors 'none'; object-src 'none'";
    await next();
});

app.UseDefaultFiles();
app.UseStaticFiles();

if (authentication.Configured)
{
    app.UseAuthentication();
    app.Use(async (context, next) =>
    {
        var method = context.Request.Method;
        var isUnsafe = HttpMethods.IsPost(method) || HttpMethods.IsPut(method) ||
            HttpMethods.IsPatch(method) || HttpMethods.IsDelete(method);
        var hasLocalSessionCookie =
            context.Request.Cookies.ContainsKey(SocksDeckAuthenticationExtensions.SecureSessionCookieName) ||
            context.Request.Cookies.ContainsKey(SocksDeckAuthenticationExtensions.HttpSessionCookieName);
        var localAuthExempt = context.Request.Path.StartsWithSegments("/api/v1/local-auth/bootstrap") ||
            context.Request.Path.StartsWithSegments("/api/v1/local-auth/login");
        if (isUnsafe && hasLocalSessionCookie && !localAuthExempt)
        {
            try
            {
                await context.RequestServices.GetRequiredService<IAntiforgery>()
                    .ValidateRequestAsync(context);
            }
            catch (AntiforgeryValidationException)
            {
                context.Response.StatusCode = StatusCodes.Status400BadRequest;
                await context.Response.WriteAsJsonAsync(new { error = "csrf_validation_failed" });
                return;
            }
        }
        await next();
    });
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

app.MapGet("/app-config.json", (IConfiguration configuration, HttpContext httpContext) =>
{
    httpContext.Response.Headers["Cache-Control"] = "no-store";
    httpContext.Response.Headers["Pragma"] = "no-cache";

    var authority = configuration["SocksDeck:Authentication:Authority"];
    var audience = configuration["SocksDeck:Authentication:Audience"];
    var clientId = configuration["SocksDeck:Web:ClientId"];
    var scope = configuration["SocksDeck:Web:Scope"];
    var redirectUriText = configuration["SocksDeck:Web:RedirectUri"];

    var authorityValid = Uri.TryCreate(authority, UriKind.Absolute, out var authorityUri) &&
        authorityUri.Scheme == Uri.UriSchemeHttps &&
        string.IsNullOrEmpty(authorityUri.UserInfo) &&
        string.IsNullOrEmpty(authorityUri.Query) &&
        string.IsNullOrEmpty(authorityUri.Fragment);
    var redirectValid = Uri.TryCreate(redirectUriText, UriKind.Absolute, out var redirectUri) &&
        redirectUri.Scheme == Uri.UriSchemeHttps &&
        redirectUri.AbsolutePath == "/" &&
        string.IsNullOrEmpty(redirectUri.UserInfo) &&
        string.IsNullOrEmpty(redirectUri.Query) &&
        string.IsNullOrEmpty(redirectUri.Fragment) &&
        string.Equals(redirectUri.Host, httpContext.Request.Host.Host, StringComparison.OrdinalIgnoreCase) &&
        (httpContext.Request.Host.Port is null
            ? redirectUri.IsDefaultPort
            : redirectUri.Port == httpContext.Request.Host.Port);

    var configured = authentication.Configured &&
        authorityValid &&
        !string.IsNullOrWhiteSpace(audience) &&
        !string.IsNullOrWhiteSpace(clientId) &&
        !string.IsNullOrWhiteSpace(scope) &&
        scope.Split(' ', StringSplitOptions.RemoveEmptyEntries).Contains("openid", StringComparer.Ordinal) &&
        redirectValid;

    return Results.Ok(new
    {
        oidcConfigured = configured,
        localAuthEnabled = persistence.Configured,
        authority = configured ? authorityUri!.AbsoluteUri : null,
        clientId = configured ? clientId : null,
        scope = configured ? scope : null,
        redirectUri = configured ? redirectUri!.AbsoluteUri : null,
        apiBaseUrl = "/"
    });
}).WithName("GetWebClientConfiguration").WithTags("Web").AllowAnonymous();


if (persistence.Configured)
{
    app.MapLocalAuthenticationEndpoints();
    app.MapHostServiceEndpoints();

    app.MapPost("/api/v1/agent/telemetry", async (
        AgentTelemetryService telemetry,
        HttpContext httpContext,
        CancellationToken cancellationToken) =>
    {
        httpContext.Response.Headers["Cache-Control"] = "no-store";
        httpContext.Response.Headers["Pragma"] = "no-cache";

        var mediaType = httpContext.Request.ContentType?.Split(';', 2)[0].Trim();
        if (!string.Equals(mediaType, "application/json", StringComparison.OrdinalIgnoreCase) ||
            !string.IsNullOrWhiteSpace(httpContext.Request.Headers["Content-Encoding"]))
            return Results.StatusCode(StatusCodes.Status415UnsupportedMediaType);

        if (httpContext.Request.ContentLength.GetValueOrDefault() > AgentTelemetryService.MaximumPayloadBytes)
            return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);

        await using var body = new MemoryStream();
        var buffer = new byte[4096];
        while (true)
        {
            var read = await httpContext.Request.Body.ReadAsync(buffer.AsMemory(), cancellationToken);
            if (read == 0) break;
            if (body.Length + read > AgentTelemetryService.MaximumPayloadBytes)
                return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
            await body.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
        }

        var headers = new AgentTelemetryHeaders(
            httpContext.Request.Headers["X-SocksDeck-Node-Id"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Timestamp"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Nonce"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Signature"].ToString());

        try
        {
            if (!await telemetry.TryAcceptAsync(headers, body.ToArray(), cancellationToken))
                return Results.Unauthorized();
            return Results.NoContent();
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "agent_telemetry_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "agent_telemetry_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .AllowAnonymous()
    .RequireRateLimiting("agent-telemetry")
    .WithName("AgentTelemetry").WithTags("Agent");
}
else
{
    app.MapPost("/api/v1/agent/telemetry", () =>
        Results.Json(new { status = "unavailable", reason = "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .AllowAnonymous()
        .RequireRateLimiting("agent-telemetry")
        .WithName("AgentTelemetryUnavailable").WithTags("Agent");
}

if (authentication.Configured && persistence.Configured)
{
    app.MapGet("/api/v1/me/tenants", async (
        System.Security.Claims.ClaimsPrincipal principal,
        TenantMembershipResolver resolver,
        CancellationToken cancellationToken) =>
    {
        var issuer = principal.FindFirst("iss")?.Value;
        var subject = principal.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
            return Results.Unauthorized();

        try
        {
            return Results.Ok(await resolver.ListActiveAsync(issuer, subject, cancellationToken));
        }
        catch (ArgumentException)
        {
            return Results.Unauthorized();
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "tenant_memberships_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "tenant_memberships_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .RequireAuthorization()
    .WithName("ListMyTenants").WithTags("Tenant");
}
else
{
    app.MapGet("/api/v1/me/tenants", () =>
        Results.Json(new { status = "unavailable", reason = !authentication.Configured
            ? "authentication_not_configured" : "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .AllowAnonymous()
        .WithName("ListMyTenantsUnavailable").WithTags("Tenant");
}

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

        if (!AgentEnrollmentRequestValidator.TryValidate(
            request, out var tokenBytes, out var publicKeySpki, out var keyFingerprint))
        {
            return Results.BadRequest(new { error = "invalid_agent_enrollment_request" });
        }

        var tokenHash = SHA256.HashData(tokenBytes);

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

if (persistence.Configured)
{
    app.MapPost("/api/v1/agent/heartbeat", async (
        AgentHeartbeatService heartbeat,
        HttpContext httpContext,
        CancellationToken cancellationToken) =>
    {
        httpContext.Response.Headers["Cache-Control"] = "no-store";
        httpContext.Response.Headers["Pragma"] = "no-cache";

        if (httpContext.Request.ContentLength.GetValueOrDefault() > 0 ||
            !string.IsNullOrWhiteSpace(httpContext.Request.Headers.TransferEncoding))
            return Results.BadRequest(new { error = "heartbeat_body_not_allowed" });

        var bodyProbe = new byte[1];
        if (await httpContext.Request.Body.ReadAsync(bodyProbe.AsMemory(), cancellationToken) != 0)
            return Results.BadRequest(new { error = "heartbeat_body_not_allowed" });

        var headers = new AgentHeartbeatHeaders(
            httpContext.Request.Headers["X-SocksDeck-Node-Id"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Timestamp"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Nonce"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Signature"].ToString());

        try
        {
            if (!await heartbeat.TryAcceptAsync(headers, cancellationToken))
                return Results.Unauthorized();
            return Results.NoContent();
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "agent_heartbeat_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "agent_heartbeat_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .AllowAnonymous()
    .RequireRateLimiting("agent-heartbeat")
    .WithName("AgentHeartbeat").WithTags("Agent");
}
else
{
    app.MapPost("/api/v1/agent/heartbeat", () =>
        Results.Json(new { status = "unavailable", reason = "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .AllowAnonymous()
        .RequireRateLimiting("agent-heartbeat")
        .WithName("AgentHeartbeatUnavailable").WithTags("Agent");
}

if (persistence.Configured)
{
    app.MapGet(AgentCommandService.PollPath, async (
        AgentCommandService commands,
        HttpContext httpContext,
        CancellationToken cancellationToken) =>
    {
        httpContext.Response.Headers["Cache-Control"] = "no-store";
        httpContext.Response.Headers["Pragma"] = "no-cache";
        if (httpContext.Request.QueryString.HasValue)
            return Results.BadRequest(new { error = "agent_command_query_not_allowed" });
        if (httpContext.Request.ContentLength.GetValueOrDefault() > 0 ||
            !string.IsNullOrWhiteSpace(httpContext.Request.Headers.TransferEncoding))
            return Results.BadRequest(new { error = "agent_command_poll_body_not_allowed" });
        var pollBodyProbe = new byte[1];
        if (await httpContext.Request.Body.ReadAsync(pollBodyProbe.AsMemory(), cancellationToken) != 0)
            return Results.BadRequest(new { error = "agent_command_poll_body_not_allowed" });

        var headers = new AgentCommandHeaders(
            httpContext.Request.Headers["X-SocksDeck-Node-Id"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Timestamp"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Nonce"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Signature"].ToString());
        try
        {
            var command = await commands.TryClaimAsync(headers, cancellationToken);
            return command is null ? Results.NoContent() : Results.Json(command);
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "agent_command_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "agent_command_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .AllowAnonymous()
    .RequireRateLimiting("agent-command")
    .WithName("PollAgentCommand").WithTags("Agent");

    app.MapPost(AgentCommandService.ResultPath, async (
        AgentCommandService commands,
        HttpContext httpContext,
        CancellationToken cancellationToken) =>
    {
        httpContext.Response.Headers["Cache-Control"] = "no-store";
        httpContext.Response.Headers["Pragma"] = "no-cache";
        var mediaType = httpContext.Request.ContentType?.Split(';', 2)[0].Trim();
        if (!string.Equals(mediaType, "application/json", StringComparison.OrdinalIgnoreCase) ||
            !string.IsNullOrWhiteSpace(httpContext.Request.Headers["Content-Encoding"]))
            return Results.StatusCode(StatusCodes.Status415UnsupportedMediaType);
        if (httpContext.Request.ContentLength.GetValueOrDefault() > AgentCommandService.MaximumResultBytes)
            return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);

        await using var body = new MemoryStream();
        var buffer = new byte[2048];
        while (true)
        {
            var read = await httpContext.Request.Body.ReadAsync(buffer.AsMemory(), cancellationToken);
            if (read == 0) break;
            if (body.Length + read > AgentCommandService.MaximumResultBytes)
                return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
            await body.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
        }

        var headers = new AgentCommandHeaders(
            httpContext.Request.Headers["X-SocksDeck-Node-Id"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Timestamp"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Nonce"].ToString(),
            httpContext.Request.Headers["X-SocksDeck-Signature"].ToString());
        try
        {
            var outcome = await commands.TryRecordResultAsync(headers, body.ToArray(), cancellationToken);
            if (outcome == AgentCommandResultOutcome.Accepted) return Results.NoContent();
            if (outcome == AgentCommandResultOutcome.Conflict)
                return Results.Conflict(new { error = "agent_command_result_conflict" });
            return Results.Unauthorized();
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "agent_command_result_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "agent_command_result_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .AllowAnonymous()
    .RequireRateLimiting("agent-command")
    .WithName("ReportAgentCommandResult").WithTags("Agent");
}
else
{
    app.MapGet(AgentCommandService.PollPath, () =>
        Results.Json(new { status = "unavailable", reason = "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .AllowAnonymous().RequireRateLimiting("agent-command")
        .WithName("PollAgentCommandUnavailable").WithTags("Agent");
    app.MapPost(AgentCommandService.ResultPath, () =>
        Results.Json(new { status = "unavailable", reason = "database_not_configured" },
            statusCode: StatusCodes.Status503ServiceUnavailable))
        .AllowAnonymous().RequireRateLimiting("agent-command")
        .WithName("ReportAgentCommandResultUnavailable").WithTags("Agent");
}

if (authentication.Configured && persistence.Configured)
{
    var tenantApi = app.MapGroup("/api/v1/tenant")
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ReadPolicyName);

    tenantApi.MapThreeProxyEndpoints();
    tenantApi.MapProtocolEngineEndpoints();
    tenantApi.MapDashboardEndpoints();

    tenantApi.MapGet("/context", (TenantRequestContext tenant) => Results.Ok(new
    {
        tenantId = tenant.Membership.TenantId,
        slug = tenant.Membership.Slug,
        displayName = tenant.Membership.DisplayName,
        role = tenant.Membership.Role
    }))
    .WithName("GetCurrentTenantContext").WithTags("Tenant");

    tenantApi.MapGet("/nodes/{nodeId:guid}/commands", async (
        Guid nodeId,
        TenantRequestContext tenant,
        AgentCommandQueueStore commandQueue,
        CancellationToken cancellationToken) =>
    {
        try
        {
            return Results.Ok(await commandQueue.ListAsync(tenant.DatabaseSession, nodeId, 50, cancellationToken));
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "agent_command_history_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "agent_command_history_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .WithName("ListAgentCommands").WithTags("Agent");

    tenantApi.MapPost("/nodes/{nodeId:guid}/commands", async (
        Guid nodeId,
        EnqueueAgentCommandRequest request,
        TenantRequestContext tenant,
        AgentCommandQueueStore commandQueue,
        TenantMembershipResolver resolver,
        System.Security.Claims.ClaimsPrincipal principal,
        CancellationToken cancellationToken) =>
    {
        var issuer = principal.FindFirst("iss")?.Value;
        var subject = principal.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
            return Results.Unauthorized();
        try
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                tenant.DatabaseSession, issuer, subject, cancellationToken);
            var result = await commandQueue.EnqueueAsync(
                tenant.DatabaseSession, actorId, nodeId, request, cancellationToken);
            await tenant.DatabaseSession.CommitAsync(cancellationToken);
            return Results.Ok(result);
        }
        catch (KeyNotFoundException)
        {
            return Results.NotFound(new { error = "node_not_found" });
        }
        catch (ArgumentException)
        {
            return Results.BadRequest(new { error = "invalid_agent_command_request" });
        }
        catch (InvalidOperationException)
        {
            return Results.Conflict(new { error = "agent_command_conflict" });
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "agent_command_queue_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "agent_command_queue_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.OperatePolicyName)
    .WithName("QueueAgentCommand").WithTags("Agent");

    tenantApi.MapGet("/nodes", async (
        TenantRequestContext tenant,
        PostgresNodeInventoryStore nodes,
        CancellationToken cancellationToken) =>
        Results.Ok(await nodes.ListAsync(tenant.DatabaseSession, cancellationToken)))
        .WithName("ListTenantNodes").WithTags("Nodes");

    tenantApi.MapPost("/nodes/{nodeId:guid}/disable", async (
        Guid nodeId,
        NodeLifecycleRequest request,
        TenantRequestContext tenant,
        NodeLifecycleService lifecycle,
        TenantMembershipResolver resolver,
        System.Security.Claims.ClaimsPrincipal principal,
        CancellationToken cancellationToken) =>
    {
        var issuer = principal.FindFirst("iss")?.Value;
        var subject = principal.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
            return Results.Unauthorized();
        try
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                tenant.DatabaseSession, issuer, subject, cancellationToken);
            var result = await lifecycle.DisableAsync(
                tenant.DatabaseSession, actorId, nodeId, request.Reason, cancellationToken);
            if (result is null) return Results.NotFound(new { error = "node_not_found" });
            await tenant.DatabaseSession.CommitAsync(cancellationToken);
            return Results.Ok(result);
        }
        catch (NodeLifecycleConflictException)
        {
            return Results.Conflict(new { error = "node_lifecycle_conflict" });
        }
        catch (ArgumentException)
        {
            return Results.BadRequest(new { error = "invalid_node_lifecycle_request" });
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "node_lifecycle_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "node_lifecycle_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .WithName("DisableTenantNode").WithTags("Nodes")
    .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
    .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024));

    tenantApi.MapPost("/nodes/{nodeId:guid}/enable", async (
        Guid nodeId,
        NodeLifecycleRequest request,
        TenantRequestContext tenant,
        NodeLifecycleService lifecycle,
        TenantMembershipResolver resolver,
        System.Security.Claims.ClaimsPrincipal principal,
        CancellationToken cancellationToken) =>
    {
        var issuer = principal.FindFirst("iss")?.Value;
        var subject = principal.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
            return Results.Unauthorized();
        try
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                tenant.DatabaseSession, issuer, subject, cancellationToken);
            var result = await lifecycle.EnableAsync(
                tenant.DatabaseSession, actorId, nodeId, request.Reason, cancellationToken);
            if (result is null) return Results.NotFound(new { error = "node_not_found" });
            await tenant.DatabaseSession.CommitAsync(cancellationToken);
            return Results.Ok(result);
        }
        catch (NodeLifecycleConflictException)
        {
            return Results.Conflict(new { error = "node_lifecycle_conflict" });
        }
        catch (ArgumentException)
        {
            return Results.BadRequest(new { error = "invalid_node_lifecycle_request" });
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "node_lifecycle_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "node_lifecycle_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .WithName("EnableTenantNode").WithTags("Nodes")
    .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
    .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024));

    tenantApi.MapPost("/nodes/{nodeId:guid}/revoke", async (
        Guid nodeId,
        NodeLifecycleRequest request,
        TenantRequestContext tenant,
        NodeLifecycleService lifecycle,
        TenantMembershipResolver resolver,
        System.Security.Claims.ClaimsPrincipal principal,
        CancellationToken cancellationToken) =>
    {
        var issuer = principal.FindFirst("iss")?.Value;
        var subject = principal.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
            return Results.Unauthorized();
        try
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                tenant.DatabaseSession, issuer, subject, cancellationToken);
            var result = await lifecycle.RevokeAsync(
                tenant.DatabaseSession, actorId, nodeId, request.Reason, cancellationToken);
            if (result is null) return Results.NotFound(new { error = "node_not_found" });
            await tenant.DatabaseSession.CommitAsync(cancellationToken);
            return Results.Ok(result);
        }
        catch (NodeLifecycleConflictException)
        {
            return Results.Conflict(new { error = "node_lifecycle_conflict" });
        }
        catch (ArgumentException)
        {
            return Results.BadRequest(new { error = "invalid_node_lifecycle_request" });
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "node_lifecycle_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (TimeoutException)
        {
            return Results.Json(new { error = "node_lifecycle_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    })
    .WithName("RevokeTenantNode").WithTags("Nodes")
    .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
    .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024));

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
