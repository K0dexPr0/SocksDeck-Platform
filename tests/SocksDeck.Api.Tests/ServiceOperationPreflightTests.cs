using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

public static class ServiceOperationPreflightTests
{
    public static void Run()
    {
        StatusPreflightAcceptsOnlyCompleteReadOnlyEnvironment();
        MutationsRemainBlockedUntilSecurityIntegrationsExist();
        RejectsTamperedPlans();
        ReportsMissingConfigurationFingerprint();
    }

    private static void StatusPreflightAcceptsOnlyCompleteReadOnlyEnvironment()
    {
        var probe = new FakeProbe { ConfigurationSha256 = new string('A', 64) };
        var plan = CreatePlan(ServiceOperation.Status);
        var result = new ServiceOperationPreflight(probe).Evaluate(plan);

        Assert(result.ReadyForReview, "A complete read-only preflight should be ready for review.");
        Assert(!result.ExecutionEnabled, "Preflight must never enable execution.");
        Assert(result.ConfigurationSha256 == probe.ConfigurationSha256, "The exact configuration fingerprint must be returned.");
        Assert(result.Blockers.Count == 0, "No blockers should remain for a complete status preflight.");
    }

    private static void MutationsRemainBlockedUntilSecurityIntegrationsExist()
    {
        var probe = new FakeProbe { ConfigurationSha256 = new string('B', 64) };
        var plan = CreatePlan(ServiceOperation.Restart);
        var result = new ServiceOperationPreflight(probe).Evaluate(plan);

        Assert(!result.ReadyForReview, "Mutating operations must remain blocked.");
        Assert(!result.ExecutionEnabled, "Preflight must never enable execution.");
        Assert(result.Blockers.Any(item => item.Code == "approval-not-integrated"), "Authenticated approval must be required.");
        Assert(result.Blockers.Any(item => item.Code == "backup-not-bound-to-operation"), "A verified backup must be bound to the authenticated operation transaction.");
        Assert(result.Blockers.Any(item => item.Code == "rollback-not-integrated"), "Verified rollback must be required.");
        Assert(result.Blockers.Any(item => item.Code == "audit-not-integrated"), "Authenticated audit must be required.");
    }

    private static void RejectsTamperedPlans()
    {
        var valid = CreatePlan(ServiceOperation.Status);
        var tampered = valid with { UnitName = "attacker.service", Arguments = ["status", "attacker.service"] };
        var result = new ServiceOperationPreflight(new FakeProbe()).Evaluate(tampered);

        Assert(result.Blockers.Any(item => item.Code == "invalid-plan"), "Tampered unit and arguments must be rejected.");
        Assert(!result.ReadyForReview, "Tampered plans must not be review-ready.");

        var executionEnabled = valid with { ExecutionEnabled = true };
        var executionResult = new ServiceOperationPreflight(new FakeProbe()).Evaluate(executionEnabled);
        Assert(executionResult.Blockers.Any(item => item.Code == "invalid-plan"),
            "A caller-created plan must not be able to enable execution.");
    }

    private static void ReportsMissingConfigurationFingerprint()
    {
        var result = new ServiceOperationPreflight(new FakeProbe { ConfigurationSha256 = null })
            .Evaluate(CreatePlan(ServiceOperation.Status));

        Assert(result.Blockers.Any(item => item.Code == "configuration-fingerprint-unavailable"),
            "Missing configuration must block preflight.");
        Assert(result.ConfigurationSha256 is null, "No fingerprint may be reported when configuration is unavailable.");
    }

    private static ServiceOperationPlan CreatePlan(ServiceOperation operation)
    {
        var reason = operation is ServiceOperation.Start or ServiceOperation.Stop or ServiceOperation.Restart
            ? "Reviewed test operation." : null;
        return new ServiceOperationPlanner().CreatePlan(
            new ServiceOperationRequest(ManagedServiceId.SocksDeckApi, operation, reason));
    }

    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private sealed class FakeProbe : IServiceOperationPreflightProbe
    {
        public bool IsLinux { get; init; } = true;
        public bool SystemctlExists { get; init; } = true;
        public bool SystemdRuntimeAvailable { get; init; } = true;
        public string? ConfigurationSha256 { get; init; } = new string('C', 64);
        public bool IsAllowlistedUnitInstalled(string unitName) => unitName == "socksdeck-api.service";
        public string? GetConfigurationSha256() => ConfigurationSha256;
    }
}
