using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

public static class ServiceOperationPlannerTests
{
    public static void Run()
    {
        CreatesOnlyAllowlistedPlans();
        RequiresChangeReasonForMutations();
        MarksMutationsAsApprovalAndRecoveryGated();
        NeverEnablesExecution();
        RejectsUnknownServiceAndOperationValues();
        DoesNotPassUserTextToSystemctlArguments();
    }

    private static void CreatesOnlyAllowlistedPlans()
    {
        var plan = new ServiceOperationPlanner().CreatePlan(new ServiceOperationRequest(ManagedServiceId.SocksDeckApi, ServiceOperation.Status));
        Assert(plan.UnitName == "socksdeck-api.service", "Unit must come from the fixed allowlist.");
        Assert(plan.Executable == "/usr/bin/systemctl", "Executable path must be fixed.");
        Assert(plan.Arguments[0] == "show" && plan.Arguments[^1] == plan.UnitName, "Status must target only the allowlisted unit.");
    }

    private static void RequiresChangeReasonForMutations()
    {
        AssertThrows<ArgumentException>(() => new ServiceOperationPlanner().CreatePlan(
            new ServiceOperationRequest(ManagedServiceId.SocksDeckApi, ServiceOperation.Restart)),
            "Mutating operations must require a change reason.");
    }

    private static void MarksMutationsAsApprovalAndRecoveryGated()
    {
        var plan = new ServiceOperationPlanner().CreatePlan(new ServiceOperationRequest(
            ManagedServiceId.SocksDeckApi, ServiceOperation.Restart, "Apply a reviewed SocksDeck API update."));
        Assert(plan.RequiresExplicitApproval && plan.RequiresBackup && plan.RequiresRollbackPlan,
            "Mutating operations must require approval, backup and rollback.");
    }

    private static void NeverEnablesExecution()
    {
        foreach (var operation in Enum.GetValues<ServiceOperation>())
        {
            var reason = operation is ServiceOperation.Start or ServiceOperation.Stop or ServiceOperation.Restart
                ? "Approved maintenance operation." : null;
            var plan = new ServiceOperationPlanner().CreatePlan(new ServiceOperationRequest(ManagedServiceId.SocksDeckApi, operation, reason));
            Assert(!plan.ExecutionEnabled && !string.IsNullOrWhiteSpace(plan.ExecutionBlockReason),
                "Planner must keep execution disabled and explain the gate.");
        }
    }

    private static void RejectsUnknownServiceAndOperationValues()
    {
        AssertThrows<ArgumentOutOfRangeException>(() => new ServiceOperationPlanner().CreatePlan(
            new ServiceOperationRequest((ManagedServiceId)999, ServiceOperation.Status)), "Unknown services must be rejected.");
        AssertThrows<ArgumentOutOfRangeException>(() => new ServiceOperationPlanner().CreatePlan(
            new ServiceOperationRequest(ManagedServiceId.SocksDeckApi, (ServiceOperation)999)), "Unknown operations must be rejected.");
    }

    private static void DoesNotPassUserTextToSystemctlArguments()
    {
        const string injectedText = "socksdeck-api.service; touch /tmp/should-not-exist";
        var plan = new ServiceOperationPlanner().CreatePlan(new ServiceOperationRequest(
            ManagedServiceId.SocksDeckApi, ServiceOperation.Restart, injectedText));
        Assert(plan.Arguments.SequenceEqual(new[] { "restart", "socksdeck-api.service" }),
            "User-supplied reason text must never become a command or argument.");
    }

    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static void AssertThrows<TException>(Action action, string message) where TException : Exception
    {
        try { action(); }
        catch (TException) { return; }
        throw new InvalidOperationException(message);
    }
}
