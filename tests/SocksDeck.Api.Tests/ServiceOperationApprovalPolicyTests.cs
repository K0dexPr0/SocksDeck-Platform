using System.Security.Claims;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

public static class ServiceOperationApprovalPolicyTests
{
    public static void Run()
    {
        RejectsUnauthenticatedAndUnidentifiedActors();
        RequiresDistinctServerGrantedPermissions();
        BindsApprovalToPlanAndConfiguration();
        RejectsTamperedPlanAndFingerprint();
    }

    private static void RejectsUnauthenticatedAndUnidentifiedActors()
    {
        AssertThrows<UnauthorizedAccessException>(
            () => ServiceOperationApprovalPolicy.GetAuthenticatedActorId(new ClaimsPrincipal(new ClaimsIdentity())),
            "Anonymous identities must not be accepted.");
        AssertThrows<UnauthorizedAccessException>(
            () => ServiceOperationApprovalPolicy.GetAuthenticatedActorId(Principal(true)),
            "An authenticated principal without a stable subject must be rejected.");
    }

    private static void RequiresDistinctServerGrantedPermissions()
    {
        var actor = Principal(true, "operator-17");
        AssertThrows<UnauthorizedAccessException>(() => ServiceOperationApprovalPolicy.RequireApprovalPermission(actor),
            "Approval permission must not be inferred from authentication alone.");
        AssertThrows<UnauthorizedAccessException>(() => ServiceOperationApprovalPolicy.RequireExecutionPermission(actor),
            "Execution permission must be separate from approval permission.");

        var approver = Principal(true, "operator-17", (ServiceOperationApprovalPolicy.ApprovalPermissionClaim, "true"));
        Assert(ServiceOperationApprovalPolicy.RequireApprovalPermission(approver) == "operator-17",
            "Actor identity must be derived from the authenticated subject claim.");
        var executor = Principal(true, "operator-18", (ServiceOperationApprovalPolicy.ExecutionPermissionClaim, "true"));
        Assert(ServiceOperationApprovalPolicy.RequireExecutionPermission(executor) == "operator-18",
            "Execution identity must be derived from the authenticated subject claim.");
    }

    private static void BindsApprovalToPlanAndConfiguration()
    {
        var plan = new ServiceOperationPlanner().CreatePlan(new ServiceOperationRequest(
            ManagedServiceId.SocksDeckApi, ServiceOperation.Restart, "Reviewed test change."));
        var fingerprint = new string('A', 64);
        var binding = ServiceOperationApprovalPolicy.ComputeBindingSha256(plan, fingerprint);
        Assert(binding.Length == 64 && binding.All(Uri.IsHexDigit), "Binding must be a SHA-256 fingerprint.");
        Assert(binding != ServiceOperationApprovalPolicy.ComputeBindingSha256(plan with { PlanId = Guid.NewGuid() }, fingerprint),
            "A different plan ID must produce a different binding.");
        Assert(binding != ServiceOperationApprovalPolicy.ComputeBindingSha256(plan, new string('B', 64)),
            "A different configuration fingerprint must produce a different binding.");
    }

    private static void RejectsTamperedPlanAndFingerprint()
    {
        var plan = new ServiceOperationPlanner().CreatePlan(new ServiceOperationRequest(
            ManagedServiceId.SocksDeckApi, ServiceOperation.Restart, "Reviewed test change."));
        AssertThrows<InvalidDataException>(() => ServiceOperationApprovalPolicy.ComputeBindingSha256(
            plan with { Arguments = ["restart", "attacker.service"] }, new string('A', 64)),
            "Caller-tampered arguments must not be bound to an approval.");
        AssertThrows<ArgumentException>(() => ServiceOperationApprovalPolicy.ComputeBindingSha256(plan, "not-a-hash"),
            "An invalid configuration fingerprint must be rejected.");
    }

    private static ClaimsPrincipal Principal(bool authenticated, string? subject = null,
        params (string Type, string Value)[] claims)
    {
        var allClaims = claims.Select(c => new Claim(c.Type, c.Value)).ToList();
        if (subject is not null) allClaims.Add(new Claim("sub", subject));
        return new ClaimsPrincipal(new ClaimsIdentity(allClaims, authenticated ? "test-authentication" : null));
    }

    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static void AssertThrows<TException>(Action action, string message) where TException : Exception
    {
        try { action(); } catch (TException) { return; }
        throw new InvalidOperationException(message);
    }
}
