using System.Diagnostics;
using System.Globalization;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;

namespace SocksDeck.Api.Inventory;

public sealed class HostInventoryService
{
    private const int MaxReportedServices = 500;
    private static readonly string[] SystemctlPaths = ["/usr/bin/systemctl", "/bin/systemctl"];

    public async Task<HostInventorySnapshot> CollectAsync(CancellationToken cancellationToken = default)
    {
        var os = GetOperatingSystem();
        return new HostInventorySnapshot(
            DateTimeOffset.UtcNow, Environment.MachineName, os.Name, os.Distribution,
            os.DistributionVersion, RuntimeInformation.OSArchitecture.ToString(),
            Environment.ProcessorCount, GetMemory(), GetDisks(), GetNetworkInterfaces(),
            await GetSystemdAsync(cancellationToken));
    }

    private static OperatingSystemInventory GetOperatingSystem()
    {
        if (!OperatingSystem.IsLinux())
            return new OperatingSystemInventory(RuntimeInformation.OSDescription, null, null);
        try
        {
            var values = File.ReadLines("/etc/os-release")
                .Select(ParseOsReleaseLine).Where(x => x.HasValue)
                .ToDictionary(x => x!.Value.Key, x => x!.Value.Value, StringComparer.Ordinal);
            values.TryGetValue("PRETTY_NAME", out var prettyName);
            values.TryGetValue("ID", out var distribution);
            values.TryGetValue("VERSION_ID", out var version);
            return new OperatingSystemInventory(
                string.IsNullOrWhiteSpace(prettyName) ? RuntimeInformation.OSDescription : prettyName,
                distribution, version);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or FormatException or ArgumentException)
        {
            return new OperatingSystemInventory(RuntimeInformation.OSDescription, null, null);
        }
    }

    private static KeyValuePair<string, string>? ParseOsReleaseLine(string line)
    {
        var separator = line.IndexOf('=');
        if (separator <= 0) return null;
        var key = line[..separator].Trim();
        if (key is not ("PRETTY_NAME" or "ID" or "VERSION_ID")) return null;
        var value = line[(separator + 1)..].Trim();
        if (value.Length >= 2 && value[0] == '"' && value[^1] == '"')
            value = value[1..^1].Replace("\\\"", "\"", StringComparison.Ordinal);
        return new KeyValuePair<string, string>(key, value);
    }

    private static MemoryInventory GetMemory()
    {
        if (!OperatingSystem.IsLinux()) return new MemoryInventory(null, null, "not-available");
        try
        {
            long? total = null, available = null;
            foreach (var line in File.ReadLines("/proc/meminfo"))
            {
                var parts = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                if (parts.Length < 2 || !long.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out var kibibytes))
                    continue;
                if (parts[0] == "MemTotal:") total = checked(kibibytes * 1024);
                if (parts[0] == "MemAvailable:") available = checked(kibibytes * 1024);
                if (total.HasValue && available.HasValue) break;
            }
            return new MemoryInventory(total, available, "proc-meminfo");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or OverflowException)
        {
            return new MemoryInventory(null, null, "unavailable");
        }
    }

    private static IReadOnlyList<DiskInventory> GetDisks()
    {
        var results = new List<DiskInventory>();
        foreach (var drive in DriveInfo.GetDrives())
        {
            try
            {
                if (drive.IsReady)
                    results.Add(new DiskInventory(drive.Name, drive.DriveFormat, drive.TotalSize, drive.AvailableFreeSpace));
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidOperationException) { }
        }
        return results;
    }

    private static IReadOnlyList<NetworkInterfaceInventory> GetNetworkInterfaces()
    {
        try
        {
            return NetworkInterface.GetAllNetworkInterfaces()
                .Select(item => new NetworkInterfaceInventory(
                    item.Name, item.NetworkInterfaceType.ToString(), item.OperationalStatus.ToString(),
                    item.Speed < 0 ? null : item.Speed)).ToArray();
        }
        catch (NetworkInformationException) { return []; }
    }

    private static async Task<SystemdInventory> GetSystemdAsync(CancellationToken cancellationToken)
    {
        if (!OperatingSystem.IsLinux()) return new SystemdInventory("not-applicable", []);
        if (!Directory.Exists("/run/systemd/system")) return new SystemdInventory("not-detected", []);
        var executable = SystemctlPaths.FirstOrDefault(File.Exists);
        if (executable is null) return new SystemdInventory("unavailable", []);

        using var process = new Process
        {
            StartInfo = new ProcessStartInfo
            {
                FileName = executable, UseShellExecute = false, RedirectStandardOutput = true,
                RedirectStandardError = true, CreateNoWindow = true
            }
        };
        foreach (var argument in new[] { "list-units", "--type=service", "--state=running", "--no-legend", "--no-pager" })
            process.StartInfo.ArgumentList.Add(argument);

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(3));
        try
        {
            if (!process.Start()) return new SystemdInventory("unavailable", []);
            var stdoutTask = process.StandardOutput.ReadToEndAsync(timeout.Token);
            var stderrTask = process.StandardError.ReadToEndAsync(timeout.Token);
            await process.WaitForExitAsync(timeout.Token);
            var output = await stdoutTask;
            _ = await stderrTask;
            if (process.ExitCode != 0) return new SystemdInventory("unavailable", []);
            var services = output.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries)
                .Select(ParseSystemdService).Where(x => x is not null)
                .Take(MaxReportedServices).Cast<SystemdServiceInventory>().ToArray();
            return new SystemdInventory("available", services);
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            TryKill(process);
            return new SystemdInventory("timeout", []);
        }
        catch (OperationCanceledException)
        {
            TryKill(process);
            throw;
        }
        catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception or IOException)
        {
            TryKill(process);
            return new SystemdInventory("unavailable", []);
        }
    }

    private static SystemdServiceInventory? ParseSystemdService(string line)
    {
        var columns = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        return columns.Length >= 4 && columns[0].EndsWith(".service", StringComparison.Ordinal)
            ? new SystemdServiceInventory(columns[0], columns[2], columns[3]) : null;
    }

    private static void TryKill(Process process)
    {
        try { if (!process.HasExited) process.Kill(entireProcessTree: true); }
        catch (InvalidOperationException) { }
        catch (System.ComponentModel.Win32Exception) { }
    }
}

public sealed record HostInventorySnapshot(
    DateTimeOffset CollectedAt, string Hostname, string OperatingSystem,
    string? Distribution, string? DistributionVersion, string Architecture,
    int LogicalProcessorCount, MemoryInventory Memory,
    IReadOnlyList<DiskInventory> Disks,
    IReadOnlyList<NetworkInterfaceInventory> NetworkInterfaces,
    SystemdInventory Systemd);
public sealed record OperatingSystemInventory(string Name, string? Distribution, string? DistributionVersion);
public sealed record MemoryInventory(long? TotalBytes, long? AvailableBytes, string Source);
public sealed record DiskInventory(string Name, string FileSystem, long TotalBytes, long AvailableBytes);
public sealed record NetworkInterfaceInventory(string Name, string Type, string Status, long? SpeedBitsPerSecond);
public sealed record SystemdInventory(string Status, IReadOnlyList<SystemdServiceInventory> RunningServices);
public sealed record SystemdServiceInventory(string Unit, string ActiveState, string SubState);
