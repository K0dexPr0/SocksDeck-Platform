using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;

namespace SocksDeck.Api.Operations;

/// <summary>Claims-based policy and persistence contracts; no persistence or execution is provided here.</summary>
public static class ServiceOperationApprovalPolicy
{
    public const string ApprovalPermissionClaim = "socksdeck:operations:approve";
    public const string ExecutionPermissionClaim = "socksdeck:operations:execute";

    public static string GetAuthenticatedActorId(ClaimsPrincipal principal)
    {
        ArgumentNullException.ThrowIfNull(principal);
        if (principal.Identity?.IsAuthenticated != true)
            throw new UnauthorizedAccessException("An authenticated identity is required.");
        var actorId = principal.FindFirst(ClaimTypes.NameIdentifier)?.Value ?? principal.FindFirst("sub")?.Value;
        if (string.IsNullOrWhiteSpace(actorId) || actorId.Length > 200)
            throw new UnauthorizedAccessException("The authenticated identity has no valid stable subject.");
        return actorId;
    }

    public static string RequireApprovalPermission(ClaimsPrincipal principal)
    {
        var actorId = GetAuthenticatedActorId(principal);
        if (!HasPermission(principal, ApprovalPermissionClaim))
            throw new UnauthorizedAccessException("The authenticated actor is not authorized to approve service operations.");
        return actorId;
    }

    public static string RequireExecutionPermission(ClaimsPrincipal principal)
    {
        var actorId = GetAuthenticatedActorId(principal);
        if (!HasPermission(principal, ExecutionPermissionClaim))
            throw new UnauthorizedAccessException("The authenticated actor is not authorized to execute service operations.");
        return actorId;
    }

    private static bool HasPermission(ClaimsPrincipal principal, string claimType) =>
        principal.Claims.Any(claim => claim.Type == claimType &&
            string.Equals(claim.Value, "true", StringComparison.OrdinalIgnoreCase));

    public static string ComputeBindingSha256(ServiceOperationPlan plan, string configurationSha256)
    {
        ArgumentNullException.ThrowIfNull(plan);
        if (plan.PlanId == Guid.Empty || plan.Service != ManagedServiceId.SocksDeckApi ||
            plan.UnitName != "socksdeck-api.service" || plan.Executable != "/usr/bin/systemctl" ||
            !Enum.IsDefined(plan.Operation))
            throw new InvalidDataException("The operation plan is outside the server-side allowlist.");
        if (string.IsNullOrWhiteSpace(configurationSha256) || configurationSha256.Length != 64 ||
            !configurationSha256.All(Uri.IsHexDigit))
            throw new ArgumentException("A valid configuration SHA-256 fingerprint is required.", nameof(configurationSha256));

        var expectedArguments = plan.Operation switch
        {
            ServiceOperation.Status => new[] { "show", "--no-pager", "--property=Id", "--property=LoadState", "--property=ActiveState", "--property=SubState", "socksdeck-api.service" },
            ServiceOperation.Start => new[] { "start", "socksdeck-api.service" },
            ServiceOperation.Stop => new[] { "stop", "socksdeck-api.service" },
            ServiceOperation.Restart => new[] { "restart", "socksdeck-api.service" },
            _ => throw new InvalidDataException("The operation is not supported.")
        };
        if (plan.Arguments is null || !plan.Arguments.SequenceEqual(expectedArguments))
            throw new InvalidDataException("The operation arguments do not match the server-side template.");

        var canonical = string.Join("\n",
            plan.PlanId.ToString("D"),
            ((int)plan.Service).ToString(System.Globalization.CultureInfo.InvariantCulture),
            plan.UnitName,
            ((int)plan.Operation).ToString(System.Globalization.CultureInfo.InvariantCulture),
            plan.Executable,
            string.Join("\n", plan.Arguments),
            configurationSha256.ToUpperInvariant());
        return Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(canonical)));
    }
}

public sealed record ServiceOperationApproval(
    Guid ApprovalId, Guid PlanId, string TargetUnit, ServiceOperation Operation,
    string ConfigurationSha256, string BindingSha256, string ApproverActorId,
    DateTimeOffset CreatedAt, DateTimeOffset ExpiresAt);

/// <summary>Production adapters must implement durable create-if-absent and atomic one-time consumption.</summary>
public interface IServiceOperationApprovalStore
{
    Task<bool> TryCreateAsync(ServiceOperationApproval approval, CancellationToken cancellationToken = default);
    Task<bool> TryConsumeAsync(Guid approvalId, string expectedBindingSha256,
        DateTimeOffset consumedAt, CancellationToken cancellationToken = default);
}

/// <summary>Append-only audit contract. Actor identity must originate from authenticated claims.</summary>
public interface IServiceOperationAuditWriter
{
    Task AppendAsync(ServiceOperationAuditEvent auditEvent, CancellationToken cancellationToken = default);
}

public sealed record ServiceOperationAuditEvent(
    Guid EventId, DateTimeOffset OccurredAt, string ActorId, string EventType,
    Guid PlanId, Guid? ApprovalId, string TargetUnit, ServiceOperation Operation,
    string ConfigurationSha256, string BindingSha256, string Outcome, string? DetailCode);
