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
                var actorId = await resolver.ResolveIdentityIdAsync(
                    tenant.DatabaseSession, issuer, subject, cancellationToken);
                HostServiceResponse result;
                try
                {
                    result = await hostd.OperateAsync(operation, unit, cancellationToken);
                }
                catch (SocketException)
                {
                    await WriteAuditAsync(tenant, actorId, unit, operation, reason,
                        false, "host_operations_broker_unavailable", null, cancellationToken);
                    await tenant.DatabaseSession.CommitAsync(cancellationToken);
                    return Results.Json(new { error = "host_operations_broker_unavailable" },
                        statusCode: StatusCodes.Status503ServiceUnavailable);
                }
                catch (IOException)
                {
                    await WriteAuditAsync(tenant, actorId, unit, operation, reason,
                        false, "host_operations_broker_unavailable", null, cancellationToken);
                    await tenant.DatabaseSession.CommitAsync(cancellationToken);
                    return Results.Json(new { error = "host_operations_broker_unavailable" },
                        statusCode: StatusCodes.Status503ServiceUnavailable);
                }
                catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
                {
                    await WriteAuditAsync(tenant, actorId, unit, operation, reason,
                        false, "host_operations_broker_timeout", null, cancellationToken);
                    await tenant.DatabaseSession.CommitAsync(cancellationToken);
                    return Results.Json(new { error = "host_operations_broker_timeout" },
                        statusCode: StatusCodes.Status503ServiceUnavailable);
                }

                if (!result.Success)
                {
                    await WriteAuditAsync(tenant, actorId, unit, operation, reason,
                        false, result.Error ?? "systemd_operation_failed",
                        result.Service, cancellationToken);
                    await tenant.DatabaseSession.CommitAsync(cancellationToken);
                    return Results.Conflict(new { error = result.Error ?? "systemd_operation_failed" });
                }

                await WriteAuditAsync(tenant, actorId, unit, operation, reason,
                    true, "completed", result.Service, cancellationToken);
                await tenant.DatabaseSession.CommitAsync(cancellationToken);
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
        TenantRequestContext tenant,
        Guid actorIdentityId,
        string unit,
        string operation,
        string reason,
        bool success,
        string detailCode,
        HostServiceStatus? status,
        CancellationToken cancellationToken)
    {
        await using var command = tenant.DatabaseSession.Connection.CreateCommand();
        command.Transaction = tenant.DatabaseSession.Transaction;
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
        Add(command, "tenant_id", tenant.Membership.TenantId);
        Add(command, "actor_identity_id", actorIdentityId);
        Add(command, "action", "host.service." + operation);
        Add(command, "resource_id", StableResourceId(unit));
        Add(command, "metadata", JsonSerializer.Serialize(new
        {
            unit,
            operation,
            reason,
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
