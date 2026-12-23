using System.Text.Json;
using System.Runtime.InteropServices;
using SocksDeck.Agent.Inventory;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent.Runtime;

public sealed record AgentCommandEnvelope(
    Guid CommandId,
    long SequenceNumber,
    string Operation,
    JsonElement Arguments,
    string PayloadSha256,
    DateTimeOffset ExpiresAt);

public sealed record AgentCommandResultRequest(
    Guid CommandId,
    string PayloadSha256,
    string Status,
    string ResultCode,
    JsonElement Result);

/// <summary>Executes only fixed, read-only operations. No shell, PowerShell, paths or caller-supplied arguments.</summary>
public sealed class AgentCommandExecutor(AgentTelemetryCollector telemetryCollector, AgentStateStore stateStore)
{
    private static readonly string[] Capabilities = ["host.services.list", "host.health.get", "agent.version.get"];
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public async Task<byte[]> ExecuteAsync(AgentCommandEnvelope command, CancellationToken cancellationToken)
    {
        if (command.CommandId == Guid.Empty || command.SequenceNumber <= 0 ||
            command.ExpiresAt <= DateTimeOffset.UtcNow ||
            command.Arguments.ValueKind != JsonValueKind.Object ||
            command.Arguments.EnumerateObject().Any())
            return CreateResult(command, "rejected", "invalid_or_expired_command", new { status = "rejected", errorCode = "invalid_or_expired_command" });

        var state = stateStore.Load();
        switch (command.Operation)
        {
            case "agent.version.get":
                return CreateResult(command, "succeeded", "ok", new
                {
                    status = "ok", agentVersion = state.AgentVersion, hostname = Environment.MachineName,
                    operatingSystem = System.Runtime.InteropServices.RuntimeInformation.OSDescription,
                    architecture = RuntimeInformation.ProcessArchitecture.ToString().ToLowerInvariant(),
                    capabilities = Capabilities
                });
            case "host.services.list":
            {
                var snapshot = await telemetryCollector.CollectAsync(cancellationToken);
                var windowsServices = WindowsServiceInventory.ListRunningServices();
                var serviceStatus = OperatingSystem.IsWindows() ? windowsServices.Status : snapshot.Systemd.Status;
                var runningServices = OperatingSystem.IsWindows() ? windowsServices.Services : snapshot.Systemd.RunningServices;
                return CreateResult(command, "succeeded", "ok", new
                {
                    status = serviceStatus,
                    services = runningServices,
                    hostname = snapshot.Hostname,
                    operatingSystem = snapshot.OperatingSystem,
                    architecture = snapshot.Architecture,
                    agentVersion = state.AgentVersion,
                    capabilities = Capabilities
                });
            }
            case "host.health.get":
            {
                var snapshot = await telemetryCollector.CollectAsync(cancellationToken);
                return CreateResult(command, "succeeded", "ok", new
                {
                    status = "ok",
                    hostname = snapshot.Hostname,
                    operatingSystem = snapshot.OperatingSystem,
                    architecture = snapshot.Architecture,
                    agentVersion = state.AgentVersion,
                    uptimeSeconds = Math.Max(0L, Environment.TickCount64 / 1000),
                    capabilities = Capabilities
                });
            }
            default:
                return CreateResult(command, "rejected", "operation_not_supported", new { status = "rejected", errorCode = "operation_not_supported" });
        }
    }

    private static byte[] CreateResult(AgentCommandEnvelope command, string status, string resultCode, object result)
    {
        var resultElement = JsonSerializer.SerializeToElement(result, JsonOptions);
        var response = new AgentCommandResultRequest(command.CommandId, command.PayloadSha256, status, resultCode, resultElement);
        var payload = JsonSerializer.SerializeToUtf8Bytes(response, JsonOptions);
        if (payload.Length > 8 * 1024)
            throw new InvalidDataException("Command result exceeds the control-plane limit.");
        return payload;
    }
}
