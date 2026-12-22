using Npgsql;
using SocksDeck.Api.Inventory;
using SocksDeck.Api.Operations;
using SocksDeck.Api.Security;
using SocksDeck.Api.Tenancy;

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
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT
                to_regclass('public.socksdeck_operation_approvals') IS NOT NULL
                AND to_regclass('public.socksdeck_operation_audit') IS NOT NULL
                AND to_regclass('public.socksdeck_tenants') IS NOT NULL
                AND to_regclass('public.socksdeck_tenant_memberships') IS NOT NULL
                AND to_regclass('public.socksdeck_external_identities') IS NOT NULL
                AND to_regprocedure('public.socksdeck_resolve_external_identity(character varying, character varying)') IS NOT NULL
                AND to_regprocedure('public.socksdeck_list_active_memberships(character varying, character varying)') IS NOT NULL
                AND (
                    SELECT count(*) = 2
                      FROM pg_proc AS p
                      JOIN pg_roles AS r ON r.oid = p.proowner
                     WHERE p.proname IN ('socksdeck_resolve_external_identity', 'socksdeck_list_active_memberships')
                       AND p.prosecdef
                       AND r.rolname = 'socksdeck_identity_resolver'
                )
                AND NOT EXISTS (
                    SELECT 1 FROM pg_roles
                     WHERE rolname = 'socksdeck_runtime' AND rolbypassrls
                )
                AND NOT EXISTS (
                    SELECT 1
                      FROM pg_auth_members AS membership
                      JOIN pg_roles AS granted_role ON granted_role.oid = membership.roleid
                      JOIN pg_roles AS member_role ON member_role.oid = membership.member
                     WHERE granted_role.rolname = 'socksdeck_identity_resolver'
                       AND member_role.rolname = 'socksdeck_runtime'
                );
            """;
        var schemaReady = (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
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
