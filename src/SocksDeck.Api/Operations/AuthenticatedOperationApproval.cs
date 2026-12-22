using System.Security.Claims;

namespace SocksDeck.Api.Operations;

/// <summary>
/// Server-side binding for a one-time approval. Implementations of
/// <see cref="IOperationApprovalStore"/> must consume approvals atomically.
/// </summary>
public sealed record OperationApprovalBinding(
    Guid ApprovalId,
    Guid PlanId,
    ManagedServiceId Service,
    ServiceOperation Operation,
    string ConfigurationSha256,
    string ApproverSubject);

public enum ApprovalConsumeStatus
{
    Consumed = 1,
    NotFound = 2,
    Expired = 3,
    AlreadyConsumed = 4,
    BindingMismatch = 5
}

public interface IOperationApprovalStore
{
    /// <summary>
    /// Atomically validates and consumes a grant matching every binding field.
    /// A grant must be single-use and expiry must be checked by the implementation.
    /// </summary>
    Task<ApprovalConsumeStatus> TryConsumeAsync(
        OperationApprovalBinding binding,
        DateTimeOffset now,
        CancellationToken cancellationToken = default);
}

public sealed record OperationAuditEvent(
    Guid EventId,
    DateTimeOffset OccurredAtUtc,
    string ActorSubject,
    string Action,
    Guid PlanId,
    Guid ApprovalId,
    ManagedServiceId Service,
    ServiceOperation Operation,
    string ConfigurationSha256);

public interface IOperationAuditSink
{
    /// <summary>
    /// Appends an audit event. Production implementations must be durable,
    /// append-only, access-controlled, and must not permit update/delete APIs.
    /// </summary>
    Task AppendAsync(OperationAuditEvent auditEvent, CancellationToken cancellationToken = default);
}

public sealed record OperationApprovalResult(
    bool Approved,
    string Code,
    string Message,
    OperationAuditEvent? AuditEvent);

/// <summary>
/// Validates approval using the authenticated server principal and a one-time,
/// server-stored grant. This service authorizes only; it never executes operations.
/// </summary>
public sealed class AuthenticatedOperationApproval
{
    public const string ApprovalPermissionClaim = "socksdeck:permission";
    public const string ApprovalPermission = "operations.approve";

    private readonly IOperationApprovalStore _approvalStore;
    private readonly IOperationAuditSink _auditSink;
    private readonly TimeProvider _timeProvider;

    public AuthenticatedOperationApproval(
        IOperationApprovalStore approvalStore,
        IOperationAuditSink auditSink,
        TimeProvider? timeProvider = null)
    {
        _approvalStore = approvalStore ?? throw new ArgumentNullException(nameof(approvalStore));
        _auditSink = auditSink ?? throw new ArgumentNullException(nameof(auditSink));
        _timeProvider = timeProvider ?? TimeProvider.System;
    }

    public async Task<OperationApprovalResult> ApproveAsync(
        ClaimsPrincipal principal,
        ServiceOperationPlan plan,
        string configurationSha256,
        Guid approvalId,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(principal);
        ArgumentNullException.ThrowIfNull(plan);

        if (principal.Identity?.IsAuthenticated != true)
            return Denied("unauthenticated", "An authenticated operator is required.");

        var actor = principal.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        if (string.IsNullOrWhiteSpace(actor))
            return Denied("actor-identity-missing", "The authenticated principal has no stable subject identifier.");

        if (!principal.Claims.Any(claim =>
                claim.Type == ApprovalPermissionClaim &&
                claim.Value == ApprovalPermission))
            return Denied("approval-permission-missing", "The authenticated operator lacks the approval permission.");

        if (approvalId == Guid.Empty || plan.PlanId == Guid.Empty ||
            !plan.RequiresExplicitApproval || !IsMutating(plan.Operation) ||
            plan.ExecutionEnabled)
            return Denied("invalid-approval-target", "Only a valid, mutating, non-executable plan can be approved.");

        if (!IsSha256(configurationSha256))
            return Denied("invalid-configuration-fingerprint", "A valid configuration SHA-256 fingerprint is required.");

        var binding = new OperationApprovalBinding(
            approvalId,
            plan.PlanId,
            plan.Service,
            plan.Operation,
            configurationSha256.ToUpperInvariant(),
            actor);

        var now = _timeProvider.GetUtcNow();
        var consumeStatus = await _approvalStore.TryConsumeAsync(binding, now, cancellationToken);
        if (consumeStatus != ApprovalConsumeStatus.Consumed)
            return Denied($"approval-{consumeStatus.ToString().ToLowerInvariant()}",
                "The approval grant is unavailable, expired, already consumed, or does not match this exact operation.");

        var auditEvent = new OperationAuditEvent(
            Guid.NewGuid(),
            now,
            actor,
            "service-operation.approved",
            plan.PlanId,
            approvalId,
            plan.Service,
            plan.Operation,
            binding.ConfigurationSha256);

        // Fail closed: if durable audit append fails, no approval result is returned.
        await _auditSink.AppendAsync(auditEvent, cancellationToken);

        return new OperationApprovalResult(true, "approved",
            "The exact operation plan was approved and audited. This does not execute it.", auditEvent);
    }

    private static OperationApprovalResult Denied(string code, string message) =>
        new(false, code, message, null);

    private static bool IsMutating(ServiceOperation operation) =>
        operation is ServiceOperation.Start or ServiceOperation.Stop or ServiceOperation.Restart;

    private static bool IsSha256(string? value) =>
        value is { Length: 64 } && value.All(Uri.IsHexDigit);
}
