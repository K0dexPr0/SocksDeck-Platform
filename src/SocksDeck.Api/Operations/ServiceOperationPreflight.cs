using System.Security.Cryptography;

namespace SocksDeck.Api.Operations;

/// <summary>
/// Read-only observations used by the preflight. The production implementation is
/// registered by the host; callers must not be able to supply these observations
/// through an HTTP request.
/// </summary>
public interface IServiceOperationPreflightProbe
{
    bool IsLinux { get; }
    bool SystemctlExists { get; }
    bool SystemdRuntimeAvailable { get; }
    bool IsAllowlistedUnitInstalled(string unitName);
    string? GetConfigurationSha256();
}

public sealed class SystemServiceOperationPreflightProbe : IServiceOperationPreflightProbe
{
    private const string SystemctlPath = "/usr/bin/systemctl";
    private static readonly string[] UnitDirectories =
    [
        "/etc/systemd/system",
        "/run/systemd/system",
        "/lib/systemd/system",
        "/usr/lib/systemd/system"
    ];

    public bool IsLinux => OperatingSystem.IsLinux();
    public bool SystemctlExists => IsLinux && File.Exists(SystemctlPath);
    public bool SystemdRuntimeAvailable => IsLinux && Directory.Exists("/run/systemd/system");

    public bool IsAllowlistedUnitInstalled(string unitName)
    {
        if (unitName != "socksdeck-api.service")
            return false;

        return UnitDirectories.Any(directory => File.Exists(Path.Combine(directory, unitName)));
    }

    public string? GetConfigurationSha256()
    {
        if (!IsLinux)
            return null;

        try
        {
            var path = SocksDeck.Api.Configuration.LocalConfigurationStore.GetDefaultConfigurationPath();
            if (!File.Exists(path))
                return null;

            var bytes = File.ReadAllBytes(path);
            return Convert.ToHexString(SHA256.HashData(bytes));
        }
        catch (Exception exception) when (
            exception is IOException or UnauthorizedAccessException or PlatformNotSupportedException)
        {
            return null;
        }
    }
}

public sealed record ServiceOperationPreflightIssue(string Code, string Message);

public sealed record ServiceOperationPreflightResult(
    Guid PlanId,
    DateTimeOffset EvaluatedAt,
    bool ReadyForReview,
    bool ExecutionEnabled,
    string? ConfigurationSha256,
    IReadOnlyList<ServiceOperationPreflightIssue> Blockers);

public sealed class ServiceOperationPreflight
{
    private const string AllowedUnit = "socksdeck-api.service";
    private const string AllowedExecutable = "/usr/bin/systemctl";
    private readonly IServiceOperationPreflightProbe _probe;

    public ServiceOperationPreflight(IServiceOperationPreflightProbe probe)
    {
        _probe = probe ?? throw new ArgumentNullException(nameof(probe));
    }

    public ServiceOperationPreflightResult Evaluate(ServiceOperationPlan plan)
    {
        ArgumentNullException.ThrowIfNull(plan);

        var blockers = new List<ServiceOperationPreflightIssue>();
        var expectedArguments = GetExpectedArguments(plan.Operation);

        if (plan.PlanId == Guid.Empty ||
            plan.Service != ManagedServiceId.SocksDeckApi ||
            plan.UnitName != AllowedUnit ||
            plan.Executable != AllowedExecutable ||
            expectedArguments is null ||
            plan.Arguments is null ||
            !plan.Arguments.SequenceEqual(expectedArguments) ||
            plan.ExecutionEnabled ||
            plan.RequiresExplicitApproval != IsMutating(plan.Operation) ||
            plan.RequiresBackup != IsMutating(plan.Operation) ||
            plan.RequiresRollbackPlan != IsMutating(plan.Operation))
        {
            blockers.Add(new("invalid-plan", "The operation plan does not match the server-side service and argument allowlist."));
        }

        if (!_probe.IsLinux)
            blockers.Add(new("unsupported-platform", "Service preflight is supported only on Linux."));
        if (!_probe.SystemctlExists)
            blockers.Add(new("systemctl-unavailable", "The fixed systemctl executable was not detected."));
        if (!_probe.SystemdRuntimeAvailable)
            blockers.Add(new("systemd-unavailable", "The systemd runtime directory was not detected."));
        if (!_probe.IsAllowlistedUnitInstalled(AllowedUnit))
            blockers.Add(new("unit-not-installed", "The allowlisted SocksDeck API systemd unit was not found."));

        var configurationSha256 = _probe.GetConfigurationSha256();
        if (string.IsNullOrWhiteSpace(configurationSha256) ||
            configurationSha256.Length != 64 ||
            !configurationSha256.All(Uri.IsHexDigit))
        {
            configurationSha256 = null;
            blockers.Add(new("configuration-fingerprint-unavailable", "A readable configuration file and its SHA-256 fingerprint are required."));
        }

        if (IsMutating(plan.Operation))
        {
            blockers.Add(new("approval-not-integrated", "Authenticated, server-side approval bound to this exact plan is not implemented."));
            blockers.Add(new("backup-not-bound-to-operation", "Integrity-checked recovery snapshots exist, but are not yet bound to an authenticated operation transaction."));
            blockers.Add(new("rollback-not-integrated", "Automatic rollback orchestration and post-operation health verification are not implemented."));
            blockers.Add(new("audit-not-integrated", "Authenticated actor attribution and append-only operation audit are not implemented."));
        }

        return new ServiceOperationPreflightResult(
            plan.PlanId,
            DateTimeOffset.UtcNow,
            blockers.Count == 0,
            false,
            configurationSha256,
            blockers);
    }

    private static bool IsMutating(ServiceOperation operation) =>
        operation is ServiceOperation.Start or ServiceOperation.Stop or ServiceOperation.Restart;

    private static IReadOnlyList<string>? GetExpectedArguments(ServiceOperation operation) =>
        operation switch
        {
            ServiceOperation.Status =>
                ["show", "--no-pager", "--property=Id", "--property=LoadState", "--property=ActiveState", "--property=SubState", AllowedUnit],
            ServiceOperation.Start => ["start", AllowedUnit],
            ServiceOperation.Stop => ["stop", AllowedUnit],
            ServiceOperation.Restart => ["restart", AllowedUnit],
            _ => null
        };
}
