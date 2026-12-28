using SocksDeck.Api.Operations;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Security;

public sealed record ThreeProxyUserHttpRequest(
    string Username, string Password, DateTimeOffset? ExpiresAt);

public sealed record ThreeProxyPasswordRotationHttpRequest(string Password);

public static class ThreeProxyEndpointExtensions
{
    public static void MapThreeProxyEndpoints(this RouteGroupBuilder tenantApi)
    {
        var group = tenantApi.MapGroup("/proxy/3proxy")
            .WithTags("3proxy SOCKS5 / HTTP CONNECT");

        group.MapGet("/status", async (
            HostServiceManager hostServices,
            ThreeProxyService proxy,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var status = (await hostServices.ListAsync(cancellationToken))
                    .SingleOrDefault(item => item.Service == ThreeProxyService.ServiceName);
                return Results.Ok(new
                {
                    engine = "3proxy",
                    service = ThreeProxyService.ServiceName,
                    socks5Port = proxy.SocksPort,
                    httpConnectPort = proxy.HttpPort,
                    status = status?.ActiveState ?? "not_installed",
                    subState = status?.SubState ?? "unknown"
                });
            }
            catch (HostServiceExecutorUnavailableException)
            {
                return Results.Json(new { error = "proxy_host_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (HostServiceExecutorException)
            {
                return Results.Json(new { error = "proxy_status_unavailable" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
        })
        .RequireRateLimiting("host-operations")
        .WithName("GetThreeProxyStatus");

        group.MapGet("/users", async (
            TenantRequestContext tenant,
            ThreeProxyService proxy,
            CancellationToken cancellationToken) =>
        {
            try
            {
                return Results.Ok(await proxy.ListAsync(tenant.DatabaseSession, cancellationToken));
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "proxy_users_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireRateLimiting("host-operations")
        .WithName("ListThreeProxyUsers");

        group.MapPost("/users", async (
            ThreeProxyUserHttpRequest request,
            TenantRequestContext tenant,
            ThreeProxyService proxy,
            CancellationToken cancellationToken) =>
        {
            try
            {
                var created = await proxy.CreateAsync(
                    tenant.DatabaseSession,
                    new ThreeProxyCreateRequest(request.Username, request.Password, request.ExpiresAt),
                    cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                var location = $"/api/v1/tenant/proxy/3proxy/users/{created.ProxyUserId:D}";
                try
                {
                    await proxy.ReconcileAsync(cancellationToken);
                    return Results.Created(location, new { user = created, configuration = "applied" });
                }
                catch (Exception exception) when (
                    exception is ThreeProxyExecutorUnavailableException or
                    ThreeProxyExecutorException or System.Data.Common.DbException or TimeoutException)
                {
                    return Results.Accepted(location, new { user = created, configuration = "pending_reconciliation" });
                }
            }
            catch (ArgumentException exception)
            {
                return Results.BadRequest(new { error = "invalid_proxy_user_request", detail = exception.Message });
            }
            catch (ThreeProxyExecutorUnavailableException)
            {
                return Results.Json(new { error = "proxy_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (ThreeProxyExecutorException)
            {
                return Results.Json(new { error = "proxy_configuration_failed" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (Npgsql.PostgresException exception) when (
                exception.SqlState == Npgsql.PostgresErrorCodes.UniqueViolation)
            {
                return Results.Conflict(new { error = "proxy_username_already_exists" });
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "proxy_user_create_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("CreateThreeProxyUser");

        group.MapPost("/users/{proxyUserId:guid}/disable", async (
            Guid proxyUserId,
            TenantRequestContext tenant,
            ThreeProxyService proxy,
            CancellationToken cancellationToken) =>
            await SetEnabledAsync(proxy, tenant, proxyUserId, false, cancellationToken))
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithName("DisableThreeProxyUser");

        group.MapPost("/users/{proxyUserId:guid}/enable", async (
            Guid proxyUserId,
            TenantRequestContext tenant,
            ThreeProxyService proxy,
            CancellationToken cancellationToken) =>
            await SetEnabledAsync(proxy, tenant, proxyUserId, true, cancellationToken))
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithName("EnableThreeProxyUser");

        group.MapPost("/users/{proxyUserId:guid}/rotate-password", async (
            Guid proxyUserId,
            ThreeProxyPasswordRotationHttpRequest request,
            TenantRequestContext tenant,
            ThreeProxyService proxy,
            CancellationToken cancellationToken) =>
        {
            try
            {
                await proxy.RotatePasswordAsync(
                    tenant.DatabaseSession, proxyUserId, request.Password, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                try
                {
                    await proxy.ReconcileAsync(cancellationToken);
                    return Results.NoContent();
                }
                catch (Exception exception) when (
                    exception is ThreeProxyExecutorUnavailableException or
                    ThreeProxyExecutorException or System.Data.Common.DbException or TimeoutException)
                {
                    return Results.Accepted(value: new { configuration = "pending_reconciliation" });
                }
            }
            catch (ArgumentException)
            {
                return Results.BadRequest(new { error = "invalid_proxy_password" });
            }
            catch (KeyNotFoundException)
            {
                return Results.NotFound(new { error = "proxy_user_not_found" });
            }
            catch (ThreeProxyExecutorUnavailableException)
            {
                return Results.Json(new { error = "proxy_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (ThreeProxyExecutorException)
            {
                return Results.Json(new { error = "proxy_configuration_failed" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "proxy_password_rotation_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("RotateThreeProxyPassword");
    }

    private static async Task<IResult> SetEnabledAsync(
        ThreeProxyService proxy, TenantRequestContext tenant,
        Guid proxyUserId, bool enabled, CancellationToken cancellationToken)
    {
        try
        {
            await proxy.SetEnabledAsync(tenant.DatabaseSession, proxyUserId, enabled, cancellationToken);
            await tenant.DatabaseSession.CommitAsync(cancellationToken);
            try
            {
                await proxy.ReconcileAsync(cancellationToken);
                return Results.NoContent();
            }
            catch (Exception exception) when (
                exception is ThreeProxyExecutorUnavailableException or
                ThreeProxyExecutorException or System.Data.Common.DbException or TimeoutException)
            {
                return Results.Accepted(value: new { configuration = "pending_reconciliation" });
            }
        }
        catch (KeyNotFoundException)
        {
            return Results.NotFound(new { error = "proxy_user_not_found_or_expired" });
        }
        catch (ThreeProxyExecutorUnavailableException)
        {
            return Results.Json(new { error = "proxy_executor_unavailable" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
        catch (ThreeProxyExecutorException)
        {
            return Results.Json(new { error = "proxy_configuration_failed" },
                statusCode: StatusCodes.Status502BadGateway);
        }
        catch (System.Data.Common.DbException)
        {
            return Results.Json(new { error = "proxy_user_update_failed" },
                statusCode: StatusCodes.Status503ServiceUnavailable);
        }
    }
}
