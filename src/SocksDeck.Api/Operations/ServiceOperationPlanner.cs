namespace SocksDeck.Api.Operations;

public enum ManagedServiceId { SocksDeckApi = 1 }
public enum ServiceOperation { Status = 1, Start = 2, Stop = 3, Restart = 4 }

public sealed record ServiceOperationRequest(ManagedServiceId Service, ServiceOperation Operation, string? ChangeReason = null);

public sealed record ServiceOperationPlan(
    Guid PlanId,
    DateTimeOffset CreatedAt,
    ManagedServiceId Service,
    string UnitName,
    ServiceOperation Operation,
    string Executable,
    IReadOnlyList<string> Arguments,
    bool RequiresExplicitApproval,
    bool RequiresBackup,
    bool RequiresRollbackPlan,
    bool ExecutionEnabled,
    string ExecutionBlockReason);

public sealed class ServiceOperationPlanner
{
    private const string SystemctlPath = "/usr/bin/systemctl";
    private static readonly IReadOnlyDictionary<ManagedServiceId, string> AllowedServices =
        new Dictionary<ManagedServiceId, string>
        {
            [ManagedServiceId.SocksDeckApi] = "socksdeck-api.service"
        };

    public ServiceOperationPlan CreatePlan(ServiceOperationRequest request)
    {
        if (!Enum.IsDefined(request.Service) || !AllowedServices.TryGetValue(request.Service, out var unitName))
            throw new ArgumentOutOfRangeException(nameof(request), "The requested service is not in the SocksDeck allowlist.");
        if (!Enum.IsDefined(request.Operation))
            throw new ArgumentOutOfRangeException(nameof(request), "The requested service operation is not supported.");

        var mutating = request.Operation is ServiceOperation.Start or ServiceOperation.Stop or ServiceOperation.Restart;
        var reason = request.ChangeReason?.Trim();
        if (mutating && string.IsNullOrWhiteSpace(reason))
            throw new ArgumentException("A change reason is required for mutating service operations.", nameof(request));
        if (reason?.Length > 500)
            throw new ArgumentException("The change reason cannot exceed 500 characters.", nameof(request));

        var arguments = BuildArguments(request.Operation, unitName);
        var platformSupported = OperatingSystem.IsLinux() && File.Exists(SystemctlPath);

        return new ServiceOperationPlan(
            Guid.NewGuid(), DateTimeOffset.UtcNow, request.Service, unitName, request.Operation,
            SystemctlPath, arguments, mutating, mutating, mutating, false,
            platformSupported
                ? "Execution is disabled until authenticated authorization, privileged-helper isolation, backup/rollback, health checks and audit integration pass security review."
                : "Execution is disabled: this planner is not running on a supported Linux system with systemctl.");
    }

    private static IReadOnlyList<string> BuildArguments(ServiceOperation operation, string unitName) =>
        operation switch
        {
            ServiceOperation.Status => ["show", "--no-pager", "--property=Id", "--property=LoadState", "--property=ActiveState", "--property=SubState", unitName],
            ServiceOperation.Start => ["start", unitName],
            ServiceOperation.Stop => ["stop", unitName],
            ServiceOperation.Restart => ["restart", unitName],
            _ => throw new ArgumentOutOfRangeException(nameof(operation))
        };
}
