using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Security;

public static class DashboardEndpointExtensions
{
    public static void MapDashboardEndpoints(this RouteGroupBuilder tenantApi)
    {
        var group = tenantApi.MapGroup("/dashboard")
            .WithTags("Dashboard");

        group.MapGet("/users", async (
            TenantRequestContext tenant,
            DashboardUserService userService,
            CancellationToken cancellationToken) =>
        {
            try
            {
                return Results.Ok(await userService.ListAsync(tenant.DatabaseSession, cancellationToken));
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "dashboard_users_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "dashboard_users_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ReadPolicyName)
        .WithName("ListDashboardUsers")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(8 * 1024));

        group.MapPut("/users/{userId:guid}/quotas", async (
            Guid userId,
            DashboardQuotaUpdateRequest request,
            TenantRequestContext tenant,
            DashboardUserService userService,
            CancellationToken cancellationToken) =>
        {
            try
            {
                await userService.UpdateQuotaAsync(tenant.DatabaseSession, userId, request, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                return Results.Ok(new { success = true });
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "dashboard_quota_update_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "dashboard_quota_update_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(8 * 1024))
        .WithName("UpdateUserQuota");

        group.MapPut("/users/{userId:guid}/password", async (
            Guid userId,
            DashboardPasswordUpdateRequest request,
            TenantRequestContext tenant,
            DashboardUserService userService,
            CancellationToken cancellationToken) =>
        {
            try
            {
                await userService.ResetPasswordAsync(tenant.DatabaseSession, userId, request, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
                return Results.Ok(new { success = true });
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "dashboard_password_reset_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "dashboard_password_reset_failed" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .RequireRateLimiting("host-operations")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(8 * 1024))
        .WithName("ResetUserPassword");
    }
}
