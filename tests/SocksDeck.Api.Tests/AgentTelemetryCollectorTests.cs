using SocksDeck.Agent.Inventory;

namespace SocksDeck.Api.Tests;

internal static class AgentTelemetryCollectorTests
{
    public static async Task RunAsync()
    {
        var snapshot = await new AgentTelemetryCollector().CollectAsync();
        Check(!string.IsNullOrWhiteSpace(snapshot.Hostname), "host telemetry includes a machine name");
        Check(!string.IsNullOrWhiteSpace(snapshot.OperatingSystem), "host telemetry includes an operating-system description");
        Check(snapshot.Architecture is "x64" or "arm64" or "x86" or "unknown",
            "host telemetry architecture is normalized");
        Check(snapshot.LogicalProcessorCount is >= 1 and <= 4096,
            "host telemetry processor count is bounded");
        Check(snapshot.NetworkInterfaceCount is >= 0 and <= 256,
            "host telemetry network-interface count is bounded");
        Check(snapshot.Disks.Count <= 16, "host telemetry disk list is bounded");
        foreach (var disk in snapshot.Disks)
            Check(disk.TotalBytes > 0 && disk.AvailableBytes >= 0 && disk.AvailableBytes <= disk.TotalBytes,
                "reported disk capacity values are internally consistent");
        if (snapshot.Memory.TotalBytes.HasValue || snapshot.Memory.AvailableBytes.HasValue)
            Check(snapshot.Memory.TotalBytes > 0 &&
                snapshot.Memory.AvailableBytes >= 0 &&
                snapshot.Memory.AvailableBytes <= snapshot.Memory.TotalBytes,
                "reported memory values are internally consistent");
        Check(snapshot.Systemd.Status is "available" or "not-detected" or "not-applicable" or "unavailable" or "timeout",
            "systemd telemetry reports a known state");
        Check(snapshot.Systemd.RunningServices.Count <= 100 &&
            snapshot.Systemd.RunningServices.All(unit => unit.Length <= 128 && unit.EndsWith(".service", StringComparison.Ordinal)),
            "running service inventory is bounded and contains service-unit names only");
        Console.WriteLine("Agent telemetry collector tests passed.");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException("Agent telemetry collector test failed: " + description + ".");
    }
}
