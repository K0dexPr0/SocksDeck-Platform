using System.Security.Claims;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

internal static class AuthenticatedOperationApprovalTests
{
    public static async Task RunAsync()
    {
        await ApprovesExactBoundPlanAndAppendsAudit();
        await RejectsUnauthenticatedOrUnprivilegedPrincipal();
        await RejectsCallerSuppliedOrInvalidIdentityAndPlan();
        await DeniesWhenGrantDoesNotMatch();
    }

    private static async Task ApprovesExactBoundPlanAndAppendsAudit()
    {
        var store = new FakeApprovalStore(ApprovalConsumeStatus.Consumed);
        var audit = new FakeAuditSink();
        var service = new AuthenticatedOperationApproval(store, audit);
        var principal = Principal(authenticated: true, subject: "operator-42", permitted: true);
        var plan = Plan();

        var result = await service.ApproveAsync(principal, plan, new string('a', 64), Guid.NewGuid());

        Assert(result.Approved, "A valid authenticated approval grant must be accepted.");
        Assert(store.Binding?.ApproverSubject == "operator-42", "Actor identity must come from authenticated claims.");
        Assert(store.Binding?.PlanId == plan.PlanId, "Approval must bind to the exact plan ID.");
        var binding = store.Binding;
        Assert(binding is not null && binding.Service == plan.Service && binding.Operation == plan.Operation,
            "Approval must bind to the exact service and operation.");
        Assert(binding?.ConfigurationSha256 == new string('A', 64),
            "Approval must bind to the normalized configuration fingerprint.");
        Assert(audit.Events.Count == 1 && audit.Events[0].ActorSubject == "operator-42",
            "A successful approval must append an actor-attributed audit event.");
        Assert(result.Message.Contains("does not execute", StringComparison.Ordinal),
            "Approval must not imply execution.");
    }

    private static async Task RejectsUnauthenticatedOrUnprivilegedPrincipal()
    {
        var store = new FakeApprovalStore(ApprovalConsumeStatus.Consumed);
        var audit = new FakeAuditSink();
        var service = new AuthenticatedOperationApproval(store, audit);

        var unauthenticated = await service.ApproveAsync(
            Principal(false, "operator-42", true), Plan(), new string('a', 64), Guid.NewGuid());
        var unprivileged = await service.ApproveAsync(
            Principal(true, "operator-42", false), Plan(), new string('a', 64), Guid.NewGuid());

        Assert(!unauthenticated.Approved && unauthenticated.Code == "unauthenticated",
            "Unauthenticated principals must be rejected.");
        Assert(!unprivileged.Approved && unprivileged.Code == "approval-permission-missing",
            "Principals without explicit approval permission must be rejected.");
        Assert(store.Calls == 0 && audit.Events.Count == 0,
            "Rejected principals must not consume grants or append approval events.");
    }

    private static async Task RejectsCallerSuppliedOrInvalidIdentityAndPlan()
    {
        var store = new FakeApprovalStore(ApprovalConsumeStatus.Consumed);
        var audit = new FakeAuditSink();
        var service = new AuthenticatedOperationApproval(store, audit);
        var noSubject = Principal(true, null, true);

        var missingSubject = await service.ApproveAsync(noSubject, Plan(), new string('a', 64), Guid.NewGuid());
        var invalidFingerprint = await service.ApproveAsync(
            Principal(true, "operator-42", true), Plan(), "not-a-hash", Guid.NewGuid());
        var statusPlan = Plan() with { Operation = ServiceOperation.Status, RequiresExplicitApproval = false };

        var invalidPlan = await service.ApproveAsync(
            Principal(true, "operator-42", true), statusPlan, new string('a', 64), Guid.NewGuid());

        Assert(!missingSubject.Approved && missingSubject.Code == "actor-identity-missing",
            "A caller cannot supply an actor when the authenticated subject claim is absent.");
        Assert(!invalidFingerprint.Approved && invalidFingerprint.Code == "invalid-configuration-fingerprint",
            "Malformed configuration fingerprints must be rejected.");
        Assert(!invalidPlan.Approved && invalidPlan.Code == "invalid-approval-target",
            "Read-only plans cannot use the mutating approval path.");
        Assert(store.Calls == 0 && audit.Events.Count == 0,
            "Invalid approval requests must not consume grants or append audit events.");
    }

    private static async Task DeniesWhenGrantDoesNotMatch()
    {
        var store = new FakeApprovalStore(ApprovalConsumeStatus.BindingMismatch);
        var audit = new FakeAuditSink();
        var service = new AuthenticatedOperationApproval(store, audit);

        var result = await service.ApproveAsync(
            Principal(true, "operator-42", true), Plan(), new string('b', 64), Guid.NewGuid());

        Assert(!result.Approved && result.Code == "approval-bindingmismatch",
            "A grant that does not match the exact plan binding must be denied.");
        Assert(audit.Events.Count == 0, "A denied grant must not create a successful approval audit event.");
    }

    private static ClaimsPrincipal Principal(bool authenticated, string? subject, bool permitted)
    {
        var claims = new List<Claim>();
        if (subject is not null) claims.Add(new Claim(ClaimTypes.NameIdentifier, subject));
        if (permitted) claims.Add(new Claim(AuthenticatedOperationApproval.ApprovalPermissionClaim,
            AuthenticatedOperationApproval.ApprovalPermission));
        return new ClaimsPrincipal(new ClaimsIdentity(claims, authenticated ? "test-auth" : null));
    }

    private static ServiceOperationPlan Plan() => new(
        Guid.NewGuid(), DateTimeOffset.UtcNow, ManagedServiceId.SocksDeckApi,
        "socksdeck-api.service", ServiceOperation.Restart, "/usr/bin/systemctl",
        ["restart", "socksdeck-api.service"], true, true, true, false, "Execution disabled.");

    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private sealed class FakeApprovalStore(ApprovalConsumeStatus status) : IOperationApprovalStore
    {
        public int Calls { get; private set; }
        public OperationApprovalBinding? Binding { get; private set; }

        public Task<ApprovalConsumeStatus> TryConsumeAsync(
            OperationApprovalBinding binding, DateTimeOffset now, CancellationToken cancellationToken = default)
        {
            Calls++;
            Binding = binding;
            return Task.FromResult(status);
        }
    }

    private sealed class FakeAuditSink : IOperationAuditSink
    {
        public List<OperationAuditEvent> Events { get; } = [];

        public Task AppendAsync(OperationAuditEvent auditEvent, CancellationToken cancellationToken = default)
        {
            Events.Add(auditEvent);
            return Task.CompletedTask;
        }
    }
}
