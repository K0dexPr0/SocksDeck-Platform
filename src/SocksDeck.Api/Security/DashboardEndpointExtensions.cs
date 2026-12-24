using SocksDeck.Api.Tenancy;
using System.Collections.Generic;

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

        group.MapGet("/metrics", async (
            TenantRequestContext tenant,
            CancellationToken cancellationToken) =>
        {
            try
            {
                await using var command = tenant.DatabaseSession.Connection.CreateCommand();
                command.Transaction = tenant.DatabaseSession.Transaction;
                command.CommandText = @"
                    SELECT 
                        node_id,
                        display_name,
                        status,
                        telemetry_snapshot,
                        telemetry_collected_at
                      FROM public.socksdeck_nodes
                     WHERE tenant_id = NULLIF(current_setting('socksdeck.tenant_id', TRUE), '')::uuid
                     ORDER BY telemetry_collected_at DESC NULLS LAST, node_id;
                    ";
                var nodes = new List<object>();
                await using var reader = await command.ExecuteReaderAsync(cancellationToken);
                while (await reader.ReadAsync(cancellationToken))
                {
                    var snapshotText = reader.IsDBNull(3) ? null : reader.GetFieldValue<string>(3);
                    nodes.Add(new
                    {
                        nodeId = reader.GetGuid(0),
                        displayName = reader.GetString(1),
                        status = reader.GetString(2),
                        telemetry = snapshotText == null ? null : System.Text.Json.JsonDocument.Parse(snapshotText),
                        collectedAt = reader.IsDBNull(4) ? null : (DateTimeOffset?)reader.GetFieldValue<DateTimeOffset>(4),
                    });
                }
                return Results.Ok(new { nodes });
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "dashboard_metrics_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "dashboard_metrics_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ReadPolicyName)
        .WithName("GetDashboardMetrics")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(8 * 1024));
    }
}
