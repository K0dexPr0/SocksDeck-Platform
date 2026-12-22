using System.Security.Claims;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Security;

public sealed record HostServiceOperationHttpRequest(string Reason, string? Confirmation);

public static class HostServiceEndpointExtensions
{
    public static void MapHostServiceEndpoints(this WebApplication app)
    {
        var group = app.MapGroup("/api/v1/host/services")
            .WithTags("Host Services");

        group.MapGet("/", async (
            HostServiceManager manager,
            CancellationToken cancellationToken) =>
        {
            if (!manager.IsConfigured)
                return Results.Json(new { error = "host_service_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            try
            {
                return Results.Ok(await manager.ListAsync(cancellationToken));
            }
            catch (HostServiceExecutorUnavailableException)
            {
                return Results.Json(new { error = "host_service_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (HostServiceExecutorException)
            {
                return Results.Json(new { error = "host_service_inventory_failed" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
        })
        .RequireAuthorization("SocksDeckPlatformHostServicesRead")
        .RequireRateLimiting("host-operations")
        .WithName("ListManagedHostServices");

        group.MapGet("/audit", async (
            int? limit,
            HostServiceAuditWriter audit,
            CancellationToken cancellationToken) =>
        {
            try
            {
                return Results.Ok(await audit.ReadRecentAsync(limit ?? 50, cancellationToken));
            }
            catch (Exception exception) when (
                exception is System.Data.Common.DbException or TimeoutException)
            {
                return Results.Json(new { error = "host_service_audit_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization("SocksDeckPlatformHostServicesRead")
        .RequireRateLimiting("host-operations")
        .WithName("ListHostServiceAudit");

        group.MapPost("/{serviceName}/{operation}", async (
            string serviceName,
            string operation,
            HostServiceOperationHttpRequest request,
            ClaimsPrincipal principal,
            HostServiceManager manager,
            HostServiceAuditWriter audit,
            CancellationToken cancellationToken) =>
        {
            if (operation is not ("start" or "stop" or "restart"))
                return Results.BadRequest(new { error = "host_service_operation_not_allowed" });
            if ((operation is "stop" or "restart") && request.Confirmation != "CONFIRM")
                return Results.BadRequest(new { error = "explicit_confirmation_required" });
            if (string.IsNullOrWhiteSpace(request.Reason) ||
                request.Reason.Trim().Length is < 3 or > 500 ||
                request.Reason.Any(char.IsControl))
                return Results.BadRequest(new { error = "operation_reason_required" });

            var issuer = principal.FindFirst("iss")?.Value;
            var subject = principal.FindFirst("sub")?.Value;
            if (string.IsNullOrWhiteSpace(issuer) || issuer.Length > 512 ||
                string.IsNullOrWhiteSpace(subject) || subject.Length > 512)
                return Results.Forbid();

            if (!manager.IsConfigured)
                return Results.Json(new { error = "host_service_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);

            IReadOnlyList<string> allowedServices;
            try
            {
                allowedServices = manager.GetAllowedServices();
            }
            catch (HostServiceExecutorUnavailableException)
            {
                return Results.Json(new { error = "host_service_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            if (!allowedServices.Contains(serviceName, StringComparer.Ordinal))
                return Results.BadRequest(new { error = "host_service_not_allowlisted" });

            var reason = request.Reason.Trim();
            try
            {
                await audit.AppendAsync(NewAudit(
                    issuer, subject, operation, serviceName, reason, "requested", null),
                    cancellationToken);
            }
            catch (Exception exception) when (
                exception is System.Data.Common.DbException or TimeoutException)
            {
                return Results.Json(new { error = "host_service_audit_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }

            try
            {
                var result = await manager.ExecuteAsync(operation, serviceName, cancellationToken);
                await audit.AppendAsync(NewAudit(
                    issuer, subject, operation, serviceName, reason, "succeeded", null),
                    cancellationToken);
                return Results.Ok(result);
            }
            catch (ArgumentException)
            {
                await TryAppendFailureAsync(audit, issuer, subject, operation, serviceName,
                    reason, "service_not_allowlisted", cancellationToken);
                return Results.BadRequest(new { error = "host_service_not_allowlisted" });
            }
            catch (HostServiceOperationFailedException exception)
            {
                await TryAppendFailureAsync(audit, issuer, subject, operation, serviceName,
                    reason, exception.Code, cancellationToken);
                return Results.Conflict(new { error = "host_service_operation_failed" });
            }
            catch (HostServiceExecutorUnavailableException)
            {
                await TryAppendFailureAsync(audit, issuer, subject, operation, serviceName,
                    reason, "executor_unavailable", cancellationToken);
                return Results.Json(new { error = "host_service_executor_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (HostServiceExecutorException)
            {
                await TryAppendFailureAsync(audit, issuer, subject, operation, serviceName,
                    reason, "executor_failed", cancellationToken);
                return Results.Json(new { error = "host_service_operation_failed" },
                    statusCode: StatusCodes.Status502BadGateway);
            }
            catch (Exception exception) when (
                exception is System.Data.Common.DbException or TimeoutException)
            {
                // The requested event is already durable. A result-audit failure is surfaced
                // explicitly rather than reporting that the operation was fully audited.
                return Results.Json(new { error = "host_service_result_audit_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization("SocksDeckPlatformHostServicesManage")
        .RequireRateLimiting("host-operations")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4 * 1024))
        .WithName("OperateManagedHostService");
    }

    private static HostServiceAuditEvent NewAudit(
        string issuer, string subject, string operation, string serviceName,
        string reason, string outcome, string? detailCode) =>
        new(Guid.NewGuid(), DateTimeOffset.UtcNow, issuer, subject,
            operation, serviceName, reason, outcome, detailCode);

    private static async Task TryAppendFailureAsync(
        HostServiceAuditWriter audit, string issuer, string subject,
        string operation, string serviceName, string reason, string code,
        CancellationToken cancellationToken)
    {
        try
        {
            await audit.AppendAsync(NewAudit(
                issuer, subject, operation, serviceName, reason, "failed", code),
                cancellationToken);
        }
        catch (Exception exception) when (
            exception is System.Data.Common.DbException or TimeoutException) { }
    }
}
