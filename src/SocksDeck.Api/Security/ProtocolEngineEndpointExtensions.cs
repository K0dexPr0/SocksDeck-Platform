using SocksDeck.Api.Operations;
using SocksDeck.Api.Tenancy;
using Npgsql;

namespace SocksDeck.Api.Security;

public sealed record ProtocolClientCreateHttpRequest(string DisplayName, DateTimeOffset? ExpiresAt);
public sealed record ProtocolClientRenewHttpRequest(DateTimeOffset ExpiresAt);

public static class ProtocolEngineEndpointExtensions
{
    public static void MapProtocolEngineEndpoints(this RouteGroupBuilder tenantApi)
    {
        var group = tenantApi.MapGroup("/protocols")
            .WithTags("Xray and sing-box protocol clients");

        group.MapGet("/status", async (
            HostServiceManager hostServices,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var services = await hostServices.ListAsync(cancellationToken);
                var xray = services.SingleOrDefault(item => item.Service == "socksdeck-xray.service");
                var singBox = services.SingleOrDefault(item => item.Service == "socksdeck-sing-box.service");
                return Results.Ok(new
                {
                    xray = new { service = "socksdeck-xray.service", status = xray?.ActiveState ?? "not_installed", port = protocols.XrayPort },
                    singBox = new { service = "socksdeck-sing-box.service", status = singBox?.ActiveState ?? "not_installed", port = protocols.SingBoxPort }
                });
            }
            catch (HostServiceExecutorUnavailableException)
            {
                return Results.Json(new { error = "protocol_host_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (HostServiceExecutorException)
            {
                return Results.Json(new { error = "protocol_engine_status_unavailable" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
        })
        .RequireRateLimiting("host-operations")
        .WithName("GetProtocolEngineStatus");

        group.MapGet("/clients", async (
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                return Results.Ok(await protocols.ListAsync(tenant.DatabaseSession, cancellationToken));
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "protocol_clients_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireRateLimiting("host-operations")
        .WithName("ListProtocolClients");

        group.MapGet("/clients/{protocolClientId:guid}", async (
            Guid protocolClientId,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var client = await protocols.GetClientAsync(
                    tenant.DatabaseSession, protocolClientId, cancellationToken);
                if (client is null)
                    return Results.NotFound(new { error = "protocol_client_not_found" });
                return Results.Ok(client);
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "protocol_client_lookup_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireRateLimiting("host-operations")
        .WithName("GetProtocolClient");

        group.MapPost("/xray/vless-reality/clients", async (
            ProtocolClientCreateHttpRequest request,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var created = await protocols.CreateVlessClientAsync(
                    tenant.DatabaseSession, request.DisplayName, request.ExpiresAt, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                var location = $"/api/v1/tenant/protocols/clients/{created.Client.ProtocolClientId:D}";
                try
                {
                    var runtime = await protocols.ReconcileAsync(cancellationToken);
                    var link = protocols.BuildShareLink(created.Client, created.Credential, runtime);
                    return Results.Created(location, new
                    {
                        client = created.Client,
                        shareLink = link,
                        configuration = "applied"
                    });
                }
                catch (Exception exception) when (IsReconciliationFailure(exception))
                {
                    return Results.Accepted(location, new
                    {
                        client = created.Client,
                        configuration = "pending_reconciliation"
                    });
                }
            }
            catch (ProtocolClientCapacityException)
            {
                return Results.Conflict(new { error = "protocol_engine_client_capacity_reached", maximumActiveClients = 1000 });
            }
            catch (ArgumentException exception)
            {
                return Results.BadRequest(new { error = "invalid_protocol_client_request", detail = exception.Message });
            }
            catch (PostgresException exception) when (
                exception.SqlState == PostgresErrorCodes.UniqueViolation)
            {
                return Results.Conflict(new { error = "protocol_client_name_already_exists" });
            }
            catch (ProtocolEngineExecutorException)
            {
                return Results.Json(new { error = "vless_configuration_rejected" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "vless_client_create_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("CreateXrayVlessRealityClient");

        group.MapPost("/sing-box/shadowsocks-2022/clients", async (
            ProtocolClientCreateHttpRequest request,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var created = await protocols.CreateShadowsocksClientAsync(
                    tenant.DatabaseSession, request.DisplayName, request.ExpiresAt, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                var location = $"/api/v1/tenant/protocols/clients/{created.Client.ProtocolClientId:D}";
                try
                {
                    var runtime = await protocols.ReconcileAsync(cancellationToken);
                    var link = protocols.BuildShareLink(created.Client, created.Credential, runtime);
                    return Results.Created(location, new
                    {
                        client = created.Client,
                        shareLink = link,
                        configuration = "applied"
                    });
                }
                catch (Exception exception) when (IsReconciliationFailure(exception))
                {
                    return Results.Accepted(location, new
                    {
                        client = created.Client,
                        configuration = "pending_reconciliation"
                    });
                }
            }
            catch (ProtocolClientCapacityException)
            {
                return Results.Conflict(new { error = "protocol_engine_client_capacity_reached", maximumActiveClients = 1000 });
            }
            catch (ArgumentException exception)
            {
                return Results.BadRequest(new { error = "invalid_protocol_client_request", detail = exception.Message });
            }
            catch (PostgresException exception) when (
                exception.SqlState == PostgresErrorCodes.UniqueViolation)
            {
                return Results.Conflict(new { error = "protocol_client_name_already_exists" });
            }
            catch (ProtocolEngineExecutorException)
            {
                return Results.Json(new { error = "shadowsocks_configuration_rejected" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "shadowsocks_client_create_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("CreateSingBoxShadowsocksClient");

        group.MapGet("/clients/{protocolClientId:guid}/share-link", async (
            Guid protocolClientId,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var link = await protocols.GetShareLinkAsync(
                    tenant.DatabaseSession, protocolClientId, cancellationToken);
                return Results.Ok(link);
            }
            catch (KeyNotFoundException)
            {
                return Results.NotFound(new { error = "protocol_client_not_found" });
            }
            catch (ProtocolEngineServiceStoppedException)
            {
                return Results.Conflict(new { error = "protocol_engine_service_stopped" });
            }
            catch (InvalidOperationException)
            {
                return Results.Conflict(new { error = "protocol_client_disabled_or_expired" });
            }
            catch (ProtocolEngineExecutorException)
            {
                return Results.Json(new { error = "protocol_engine_configuration_rejected" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (Exception exception) when (IsReconciliationFailure(exception))
            {
                return Results.Json(new { error = "protocol_engine_reconciliation_pending" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithName("GetProtocolClientShareLink");

        group.MapPost("/clients/{protocolClientId:guid}/disable", async (
            Guid protocolClientId,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
            await SetEnabledAsync(protocols, tenant, protocolClientId, false, cancellationToken))
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithName("DisableProtocolClient");

        group.MapPost("/clients/{protocolClientId:guid}/enable", async (
            Guid protocolClientId,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
            await SetEnabledAsync(protocols, tenant, protocolClientId, true, cancellationToken))
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithName("EnableProtocolClient");

        group.MapPost("/clients/{protocolClientId:guid}/renew", async (
            Guid protocolClientId,
            ProtocolClientRenewHttpRequest request,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var client = await protocols.UpdateExpiryAsync(
                    tenant.DatabaseSession, protocolClientId, request.ExpiresAt, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                try
                {
                    await protocols.ReconcileAsync(cancellationToken);
                    return Results.Ok(new { client, configuration = "applied" });
                }
                catch (Exception exception) when (IsReconciliationFailure(exception))
                {
                    return Results.Accepted(value: new
                    {
                        client,
                        configuration = "pending_reconciliation"
                    });
                }
            }
            catch (ArgumentException exception)
            {
                return Results.BadRequest(new { error = "invalid_protocol_client_expiry", detail = exception.Message });
            }
            catch (KeyNotFoundException)
            {
                return Results.NotFound(new { error = "protocol_client_not_found" });
            }
            catch (ProtocolEngineExecutorException)
            {
                return Results.Json(new { error = "protocol_client_expiry_configuration_rejected" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "protocol_client_expiry_update_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithName("RenewProtocolClient");

        group.MapPost("/clients/{protocolClientId:guid}/rotate-credential", async (
            Guid protocolClientId,
            TenantRequestContext tenant,
            ProtocolEngineService protocols,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var rotated = await protocols.RotateCredentialAsync(
                    tenant.DatabaseSession, protocolClientId, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                try
                {
                    var runtime = await protocols.ReconcileAsync(cancellationToken);
                    return Results.Ok(new
                    {
                        client = rotated.Client,
                        shareLink = protocols.BuildShareLink(rotated.Client, rotated.Credential, runtime),
                        configuration = "applied"
                    });
                }
                catch (Exception exception) when (IsReconciliationFailure(exception))
                {
                    return Results.Accepted(value: new
                    {
                        client = rotated.Client,
                        configuration = "pending_reconciliation"
                    });
                }
            }
            catch (KeyNotFoundException)
            {
                return Results.NotFound(new { error = "protocol_client_not_found" });
            }
            catch (ProtocolEngineExecutorException)
            {
                return Results.Json(new { error = "protocol_credential_configuration_rejected" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "protocol_credential_rotation_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithName("RotateProtocolClientCredential");
    }

    private static async Task<IResult> SetEnabledAsync(
        ProtocolEngineService protocols, TenantRequestContext tenant,
        Guid protocolClientId, bool enabled, CancellationToken cancellationToken)
    {
        try
        {
            await protocols.SetEnabledAsync(
                tenant.DatabaseSession, protocolClientId, enabled, cancellationToken);
            await tenant.DatabaseSession.CommitAsync(cancellationToken);
            try
            {
                await protocols.ReconcileAsync(cancellationToken);
                return Results.NoContent();
            }
            catch (Exception exception) when (IsReconciliationFailure(exception))
            {
                return Results.Accepted(value: new { configuration = "pending_reconciliation" });
            }
        }
        catch (KeyNotFoundException)
        {
            return Results.NotFound(new { error = "protocol_client_not_found_or_expired" });
        }
        catch (ProtocolEngineExecutorException)
        {
            return Results.Json(new { error = "protocol_client_configuration_rejected" },
                statusCode: StatusCodes.Status502BadGateway);
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "protocol_client_update_failed" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    }

    private static bool IsReconciliationFailure(Exception exception) =>
        exception is ProtocolEngineExecutorUnavailableException or
        System.Data.Common.DbException or TimeoutException;
}
