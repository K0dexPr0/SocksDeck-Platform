using System.Data.Common;
using System.Security.Claims;
using System.Text.Json;
using System.Net.Sockets;
using SocksDeck.Api.HostManagement;
using Npgsql;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.ProxyManagement;

public sealed record CreateProxyInboundRequest(string Protocol, string ListenAddress, int ListenPort);
public sealed record CreateProxyClientRequest(
    string Username, string Password, bool AllowSocks5, bool AllowHttpConnect,
    long? DailyQuotaMb, DateTimeOffset? ExpiresAt);
public sealed record SetProxyEnabledRequest(bool Enabled, string Reason);

public static class ProxyManagementEndpoints
{
    public static RouteGroupBuilder MapProxyManagementEndpoints(this RouteGroupBuilder tenantApi)
    {
        tenantApi.MapGet("/proxies", async (
            TenantRequestContext tenant,
            ProxyManagementService proxies,
            CancellationToken cancellationToken) =>
        {
            var tenantId = tenant.Membership.TenantId;
            var inbounds = await proxies.GetInboundsAsync(
                tenant.DatabaseSession, tenantId, cancellationToken);
            var clients = await proxies.GetClientsAsync(
                tenant.DatabaseSession, tenantId, cancellationToken);
            return Results.Ok(new { engine = "3proxy", inbounds, clients });
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ReadPolicyName)
        .WithName("GetTenantProxyConfiguration").WithTags("Proxies");

        tenantApi.MapPost("/proxies/inbounds", async (
            CreateProxyInboundRequest request,
            TenantRequestContext tenant,
            TenantMembershipResolver resolver,
            ProxyManagementService proxies,
            HostdClient hostd,
            ClaimsPrincipal principal,
            CancellationToken cancellationToken) =>
        {
            if (!hostd.IsStandalone)
                return Results.NotFound();

            var (issuer, subject) = GetIdentity(principal);
            if (issuer is null || subject is null)
                return Results.Unauthorized();

            try
            {
                var tenantId = tenant.Membership.TenantId;
                var actorId = await resolver.ResolveIdentityIdAsync(
                    tenant.DatabaseSession, issuer, subject, cancellationToken);
                var inbound = await proxies.CreateInboundAsync(
                    tenant.DatabaseSession, tenantId, actorId, request.Protocol,
                    request.ListenAddress, request.ListenPort, cancellationToken);
                await WriteAuditAsync(tenant.DatabaseSession, tenantId, actorId,
                    "proxy.inbound.create", "proxy_inbound", inbound.InboundId,
                    new { inbound.Protocol, inbound.ListenAddress, inbound.ListenPort },
                    cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);

                var applied = await ReconcileAsync(
                    resolver, proxies, issuer, subject, tenantId, cancellationToken);
                if (!applied.Success)
                    return Results.Json(new
                    {
                        inbound,
                        reconciliationRequired = true,
                        error = applied.Error ?? "proxy_configuration_apply_failed"
                    }, statusCode: StatusCodes.Status503ServiceUnavailable);

                return Results.Created($"/api/v1/tenant/proxies/inbounds/{inbound.InboundId}", inbound);
            }
            catch (ArgumentException exception)
            {
                return Results.BadRequest(new { error = exception.Message });
            }
            catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
            {
                return Results.Conflict(new { error = "proxy_listener_port_already_registered" });
            }
            catch (DbException)
            {
                return Results.Json(new { error = "proxy_database_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("CreateTenantProxyInbound").WithTags("Proxies");

        tenantApi.MapPost("/proxies/clients", async (
            CreateProxyClientRequest request,
            TenantRequestContext tenant,
            TenantMembershipResolver resolver,
            ProxyManagementService proxies,
            HostdClient hostd,
            ClaimsPrincipal principal,
            CancellationToken cancellationToken) =>
        {
            if (!hostd.IsStandalone)
                return Results.NotFound();

            var (issuer, subject) = GetIdentity(principal);
            if (issuer is null || subject is null)
                return Results.Unauthorized();

            try
            {
                var tenantId = tenant.Membership.TenantId;
                var actorId = await resolver.ResolveIdentityIdAsync(
                    tenant.DatabaseSession, issuer, subject, cancellationToken);
                var client = await proxies.CreateClientAsync(
                    tenant.DatabaseSession, tenantId, actorId, request.Username,
                    request.Password, request.AllowSocks5, request.AllowHttpConnect,
                    request.DailyQuotaMb, request.ExpiresAt, cancellationToken);
                await WriteAuditAsync(tenant.DatabaseSession, tenantId, actorId,
                    "proxy.client.create", "proxy_client", client.ClientId,
                    new
                    {
                        client.Username, client.AllowSocks5, client.AllowHttpConnect,
                        client.DailyQuotaMb, client.ExpiresAt
                    }, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);

                var applied = await ReconcileAsync(
                    resolver, proxies, issuer, subject, tenantId, cancellationToken);
                if (!applied.Success)
                    return Results.Json(new
                    {
                        client,
                        reconciliationRequired = true,
                        error = applied.Error ?? "proxy_configuration_apply_failed"
                    }, statusCode: StatusCodes.Status503ServiceUnavailable);

                return Results.Created($"/api/v1/tenant/proxies/clients/{client.ClientId}", client);
            }
            catch (ArgumentException exception)
            {
                return Results.BadRequest(new { error = exception.Message });
            }
            catch (InvalidOperationException exception)
            {
                return Results.Json(new { error = exception.Message },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "proxy_password_hashing_timeout" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (PostgresException exception) when (exception.SqlState == PostgresErrorCodes.UniqueViolation)
            {
                return Results.Conflict(new { error = "proxy_username_already_exists" });
            }
            catch (DbException)
            {
                return Results.Json(new { error = "proxy_database_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(8 * 1024))
        .WithName("CreateTenantProxyClient").WithTags("Proxies");

        tenantApi.MapPost("/proxies/clients/{clientId:guid}/enabled", async (
            Guid clientId,
            SetProxyEnabledRequest request,
            TenantRequestContext tenant,
            TenantMembershipResolver resolver,
            ProxyManagementService proxies,
            HostdClient hostd,
            ClaimsPrincipal principal,
            CancellationToken cancellationToken) =>
        {
            if (!hostd.IsStandalone)
                return Results.NotFound();
            if (!ValidReason(request.Reason))
                return Results.BadRequest(new { error = "valid_change_reason_required" });

            var (issuer, subject) = GetIdentity(principal);
            if (issuer is null || subject is null)
                return Results.Unauthorized();

            try
            {
                var tenantId = tenant.Membership.TenantId;
                var actorId = await resolver.ResolveIdentityIdAsync(
                    tenant.DatabaseSession, issuer, subject, cancellationToken);
                if (!await proxies.SetClientEnabledAsync(
                    tenant.DatabaseSession, tenantId, clientId, request.Enabled, cancellationToken))
                    return Results.NotFound();

                await WriteAuditAsync(tenant.DatabaseSession, tenantId, actorId,
                    request.Enabled ? "proxy.client.enable" : "proxy.client.disable",
                    "proxy_client", clientId, new { request.Reason }, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);

                var applied = await ReconcileAsync(
                    resolver, proxies, issuer, subject, tenantId, cancellationToken);
                if (!applied.Success)
                    return Results.Json(new { reconciliationRequired = true, error = applied.Error },
                        statusCode: StatusCodes.Status503ServiceUnavailable);
                return Results.NoContent();
            }
            catch (DbException)
            {
                return Results.Json(new { error = "proxy_database_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("SetTenantProxyClientEnabled").WithTags("Proxies");

        tenantApi.MapPost("/proxies/inbounds/{inboundId:guid}/enabled", async (
            Guid inboundId,
            SetProxyEnabledRequest request,
            TenantRequestContext tenant,
            TenantMembershipResolver resolver,
            ProxyManagementService proxies,
            HostdClient hostd,
            ClaimsPrincipal principal,
            CancellationToken cancellationToken) =>
        {
            if (!hostd.IsStandalone)
                return Results.NotFound();
            if (!ValidReason(request.Reason))
                return Results.BadRequest(new { error = "valid_change_reason_required" });

            var (issuer, subject) = GetIdentity(principal);
            if (issuer is null || subject is null)
                return Results.Unauthorized();

            try
            {
                var tenantId = tenant.Membership.TenantId;
                var actorId = await resolver.ResolveIdentityIdAsync(
                    tenant.DatabaseSession, issuer, subject, cancellationToken);
                if (!await proxies.SetInboundEnabledAsync(
                    tenant.DatabaseSession, tenantId, inboundId, request.Enabled, cancellationToken))
                    return Results.NotFound();

                await WriteAuditAsync(tenant.DatabaseSession, tenantId, actorId,
                    request.Enabled ? "proxy.inbound.enable" : "proxy.inbound.disable",
                    "proxy_inbound", inboundId, new { request.Reason }, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);

                var applied = await ReconcileAsync(
                    resolver, proxies, issuer, subject, tenantId, cancellationToken);
                if (!applied.Success)
                    return Results.Json(new { reconciliationRequired = true, error = applied.Error },
                        statusCode: StatusCodes.Status503ServiceUnavailable);
                return Results.NoContent();
            }
            catch (DbException)
            {
                return Results.Json(new { error = "proxy_database_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("SetTenantProxyInboundEnabled").WithTags("Proxies");

        tenantApi.MapPost("/proxies/reconcile", async (
            TenantRequestContext tenant,
            TenantMembershipResolver resolver,
            ProxyManagementService proxies,
            HostdClient hostd,
            ClaimsPrincipal principal,
            CancellationToken cancellationToken) =>
        {
            if (!hostd.IsStandalone)
                return Results.NotFound();

            var (issuer, subject) = GetIdentity(principal);
            if (issuer is null || subject is null)
                return Results.Unauthorized();

            try
            {
                var result = await proxies.ReconcileAsync(
                    tenant.DatabaseSession, tenant.Membership.TenantId, cancellationToken);
                if (!result.Success)
                    return Results.Json(new { error = result.Error ?? "proxy_configuration_apply_failed" },
                        statusCode: StatusCodes.Status503ServiceUnavailable);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                return Results.Ok(result.Service);
            }
            catch (SocketException)
            {
                return Results.Json(new { error = "host_operations_broker_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (IOException)
            {
                return Results.Json(new { error = "host_operations_broker_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (DbException)
            {
                return Results.Json(new { error = "proxy_database_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .WithName("ReconcileTenantProxyConfiguration").WithTags("Proxies");

        return tenantApi;
    }

    private static async Task<HostServiceResponse> ReconcileAsync(
        TenantMembershipResolver resolver, ProxyManagementService proxies,
        string issuer, string subject, Guid tenantId, CancellationToken cancellationToken)
    {
        await using var session = await resolver.OpenTenantSessionAsync(
            issuer, subject, tenantId, cancellationToken);
        HostServiceResponse result;
        try
        {
            result = await proxies.ReconcileAsync(session, tenantId, cancellationToken);
        }
        catch (SocketException)
        {
            result = new HostServiceResponse(false, "host_operations_broker_unavailable");
        }
        catch (IOException)
        {
            result = new HostServiceResponse(false, "host_operations_broker_unavailable");
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            result = new HostServiceResponse(false, "host_operations_broker_timeout");
        }
        await session.CommitAsync(cancellationToken);
        return result;
    }

    private static (string? Issuer, string? Subject) GetIdentity(ClaimsPrincipal principal) =>
        (principal.FindFirst("iss")?.Value, principal.FindFirst("sub")?.Value);

    private static bool ValidReason(string? reason) =>
        !string.IsNullOrWhiteSpace(reason) && reason.Trim().Length <= 500 &&
        !reason.Any(char.IsControl);

    private static async Task WriteAuditAsync(
        TenantDatabaseSession session, Guid tenantId, Guid actorIdentityId,
        string action, string resourceType, Guid resourceId, object metadata,
        CancellationToken cancellationToken)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            INSERT INTO socksdeck_tenant_audit (
                audit_id, tenant_id, actor_identity_id, action,
                resource_type, resource_id, metadata
            ) VALUES (
                @audit_id, @tenant_id, @actor_identity_id, @action,
                @resource_type, @resource_id, @metadata::jsonb
            );
            """;
        Add(command, "audit_id", Guid.NewGuid());
        Add(command, "tenant_id", tenantId);
        Add(command, "actor_identity_id", actorIdentityId);
        Add(command, "action", action);
        Add(command, "resource_type", resourceType);
        Add(command, "resource_id", resourceId);
        Add(command, "metadata", JsonSerializer.Serialize(metadata));
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
