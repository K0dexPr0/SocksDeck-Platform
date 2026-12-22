using System.Data.Common;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Net.Sockets;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.HostManagement;

public sealed record HostServiceOperationRequest(string Reason);

public static class HostManagementEndpoints
{
    public static RouteGroupBuilder MapHostManagementEndpoints(this RouteGroupBuilder tenantApi)
    {
        tenantApi.MapGet("/host/services", async (
            HostdClient hostd,
            CancellationToken cancellationToken) =>
        {
            if (!hostd.IsStandalone)
                return Results.NotFound();
            try
            {
                var result = await hostd.ListAsync(cancellationToken);
                if (!result.Success)
                    return Results.Json(new { error = result.Error ?? "host_inventory_unavailable" },
                        statusCode: StatusCodes.Status503ServiceUnavailable);
                return Results.Ok(result.Services ?? Array.Empty<HostServiceStatus>());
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
            catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
            {
                return Results.Json(new { error = "host_operations_broker_timeout" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ReadPolicyName)
        .WithName("ListLocalHostServices").WithTags("Host");

        tenantApi.MapPost("/host/services/{unit}/{operation}", async (
            string unit,
            string operation,
            HostServiceOperationRequest request,
            TenantRequestContext tenant,
            TenantMembershipResolver resolver,
            HostdClient hostd,
            System.Security.Claims.ClaimsPrincipal principal,
            CancellationToken cancellationToken) =>
        {
            if (!hostd.IsStandalone)
                return Results.NotFound();
            if (!HostdClient.IsMutableUnit(unit) ||
                operation is not ("start" or "stop" or "restart"))
                return Results.BadRequest(new { error = "host_service_operation_not_allowlisted" });

            var reason = request.Reason?.Trim();
            if (string.IsNullOrWhiteSpace(reason) || reason.Length > 500 ||
                reason.Any(char.IsControl))
                return Results.BadRequest(new { error = "valid_change_reason_required" });

            var issuer = principal.FindFirst("iss")?.Value;
            var subject = principal.FindFirst("sub")?.Value;
            if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
                return Results.Unauthorized();

            try
            {
                var tenantId = tenant.Membership.TenantId;
                var actorId = await resolver.ResolveIdentityIdAsync(
                    tenant.DatabaseSession, issuer, subject, cancellationToken);

                // Commit the request intent before calling the privileged broker.
                // If the API crashes during the systemd operation, the audit trail
                // still records that an administrator requested the change.
                await WriteAuditAsync(tenant.DatabaseSession, tenantId, actorId,
                    unit, operation, reason, "requested", false, "request_accepted",
                    null, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);

                HostServiceResponse result;
                try
                {
                    result = await hostd.OperateAsync(operation, unit, cancellationToken);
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

                await using var outcomeSession = await resolver.OpenTenantSessionAsync(
                    issuer, subject, tenantId, cancellationToken);
                var success = result.Success;
                var detailCode = success ? "completed" : result.Error ?? "systemd_operation_failed";
                await WriteAuditAsync(outcomeSession, tenantId, actorId,
                    unit, operation, reason, success ? "completed" : "failed",
                    success, detailCode, result.Service, cancellationToken);
                await outcomeSession.CommitAsync(cancellationToken);

                if (!success)
                {
                    var statusCode = detailCode.Contains("unavailable", StringComparison.Ordinal)
                        ? StatusCodes.Status503ServiceUnavailable
                        : StatusCodes.Status409Conflict;
                    return Results.Json(new { error = detailCode }, statusCode: statusCode);
                }

                return Results.Ok(result.Service);
            }
            catch (ArgumentException)
            {
                return Results.Unauthorized();
            }
            catch (DbException)
            {
                return Results.Json(new { error = "host_service_audit_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "host_service_audit_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization(TenantAuthorizationServiceCollectionExtensions.ManagePolicyName)
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("OperateLocalHostService").WithTags("Host");

        return tenantApi;
    }

    private static async Task WriteAuditAsync(
        TenantDatabaseSession session,
        Guid tenantId,
        Guid actorIdentityId,
        string unit,
        string operation,
        string reason,
        string phase,
        bool success,
        string detailCode,
        HostServiceStatus? status,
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
                'host_service', @resource_id, @metadata::jsonb
            );
            """;
        Add(command, "audit_id", Guid.NewGuid());
        Add(command, "tenant_id", tenantId);
        Add(command, "actor_identity_id", actorIdentityId);
        Add(command, "action", "host.service." + operation + "." + phase);
        Add(command, "resource_id", StableResourceId(unit));
        Add(command, "metadata", JsonSerializer.Serialize(new
        {
            unit,
            operation,
            reason,
            phase,
            success,
            detailCode,
            activeState = status?.ActiveState,
            subState = status?.SubState
        }));
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    private static Guid StableResourceId(string unit)
    {
        var digest = SHA256.HashData(Encoding.UTF8.GetBytes("socksdeck-host-service:" + unit));
        return new Guid(digest.AsSpan(0, 16));
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
