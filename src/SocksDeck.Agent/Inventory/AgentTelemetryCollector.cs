using System.Diagnostics;
using System.Globalization;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;

namespace SocksDeck.Agent.Inventory;

public sealed record AgentMemoryTelemetry(long? TotalBytes, long? AvailableBytes, string Source);
public sealed record AgentDiskTelemetry(string MountPoint, string FileSystem, long TotalBytes, long AvailableBytes);
public sealed record AgentSystemdTelemetry(string Status, IReadOnlyList<string> RunningServices);
public sealed record AgentTelemetrySnapshot(
    DateTimeOffset CollectedAt,
    string Hostname,
    string OperatingSystem,
    string? Distribution,
    string? DistributionVersion,
    string Architecture,
    int LogicalProcessorCount,
    AgentMemoryTelemetry Memory,
    IReadOnlyList<AgentDiskTelemetry> Disks,
    int NetworkInterfaceCount,
    AgentSystemdTelemetry Systemd);

/// <summary>
/// Collects bounded, read-only host telemetry. It does not collect IP addresses,
/// process command lines, environment variables, credentials or arbitrary files.
/// </summary>
public sealed class AgentTelemetryCollector
{
    private static readonly string[] SystemctlPaths = ["/usr/bin/systemctl", "/bin/systemctl"];
    private const int MaximumDisks = 16;
    private const int MaximumRunningServices = 100;

    public async Task<AgentTelemetrySnapshot> CollectAsync(CancellationToken cancellationToken = default)
    {
        var os = GetOperatingSystem();
        return new AgentTelemetrySnapshot(
            DateTimeOffset.UtcNow,
            Environment.MachineName,
            os.Name,
            os.Distribution,
            os.Version,
            GetArchitecture(),
            Math.Clamp(Environment.ProcessorCount, 1, 4096),
            GetMemory(),
            GetDisks(),
            GetNetworkInterfaceCount(),
            await GetSystemdAsync(cancellationToken));
    }

    private static (string Name, string? Distribution, string? Version) GetOperatingSystem()
    {
        if (!OperatingSystem.IsLinux())
            return (RuntimeInformation.OSDescription, null, null);

        try
        {
            var values = File.ReadLines("/etc/os-release")
                .Select(line =>
                {
                    var separator = line.IndexOf('=');
                    if (separator <= 0) return (Key: (string?)null, Value: (string?)null);
                    var key = line[..separator].Trim();
                    if (key is not ("PRETTY_NAME" or "ID" or "VERSION_ID"))
                        return (Key: (string?)null, Value: (string?)null);
                    var value = line[(separator + 1)..].Trim();
                    if (value.Length >= 2 && value[0] == '"' && value[^1] == '"')
                        value = value[1..^1].Replace("\\\"", "\"", StringComparison.Ordinal);
                    return (Key: key, Value: value);
                })
                .Where(item => item.Key is not null)
                .ToDictionary(item => item.Key!, item => item.Value!, StringComparer.Ordinal);
            values.TryGetValue("PRETTY_NAME", out var name);
            values.TryGetValue("ID", out var distribution);
            values.TryGetValue("VERSION_ID", out var version);
            return (string.IsNullOrWhiteSpace(name) ? RuntimeInformation.OSDescription : name,
                distribution, version);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or FormatException or ArgumentException or System.Security.SecurityException)
        {
            return (RuntimeInformation.OSDescription, null, null);
        }
    }

    private static string GetArchitecture() => RuntimeInformation.OSArchitecture switch
    {
        Architecture.X64 => "x64",
        Architecture.Arm64 => "arm64",
        Architecture.X86 => "x86",
        _ => RuntimeInformation.OSArchitecture.ToString().ToLowerInvariant()
    };

    private static AgentMemoryTelemetry GetMemory()
    {
        if (OperatingSystem.IsLinux())
        {
            try
            {
                long? total = null;
                long? available = null;
                foreach (var line in File.ReadLines("/proc/meminfo"))
                {
                    var parts = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                    if (parts.Length < 2 ||
                        !long.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out var kibibytes))
                        continue;
                    if (parts[0] == "MemTotal:") total = checked(kibibytes * 1024);
                    if (parts[0] == "MemAvailable:") available = checked(kibibytes * 1024);
                    if (total.HasValue && available.HasValue) break;
                }
                return new AgentMemoryTelemetry(total, available, "proc-meminfo");
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or OverflowException)
            {
                return new AgentMemoryTelemetry(null, null, "unavailable");
            }
        }

        if (OperatingSystem.IsWindows())
        {
            try
            {
                var status = new MemoryStatusEx { Length = (uint)Marshal.SizeOf<MemoryStatusEx>() };
                if (GlobalMemoryStatusEx(ref status))
                    return new AgentMemoryTelemetry(
                        checked((long)status.TotalPhysical),
                        checked((long)status.AvailablePhysical),
                        "GlobalMemoryStatusEx");
            }
            catch (Exception exception) when (exception is DllNotFoundException or EntryPointNotFoundException or OverflowException)
            {
                return new AgentMemoryTelemetry(null, null, "unavailable");
            }
        }

        return new AgentMemoryTelemetry(null, null, "not-available");
    }

    private static IReadOnlyList<AgentDiskTelemetry> GetDisks()
    {
        var disks = new List<AgentDiskTelemetry>();
        DriveInfo[] drives;
        try { drives = DriveInfo.GetDrives(); }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or System.Security.SecurityException)
        { return disks; }
        foreach (var drive in drives)
        {
            if (disks.Count >= MaximumDisks) break;
            try
            {
                if (drive.DriveType != DriveType.Fixed || !drive.IsReady) continue;
                var total = drive.TotalSize;
                var available = drive.AvailableFreeSpace;
                if (total < 0 || available < 0 || available > total) continue;
                disks.Add(new AgentDiskTelemetry(
                    drive.Name, drive.DriveFormat, total, available));
            }
            catch (Exception exception) when (
                exception is IOException or UnauthorizedAccessException or InvalidOperationException or System.Security.SecurityException)
            {
                // A removable or concurrently detached volume is omitted.
            }
        }
        return disks;
    }

    private static int GetNetworkInterfaceCount()
    {
        try { return Math.Clamp(NetworkInterface.GetAllNetworkInterfaces().Length, 0, 256); }
        catch (Exception exception) when (exception is NetworkInformationException or PlatformNotSupportedException) { return 0; }
    }

    private static async Task<AgentSystemdTelemetry> GetSystemdAsync(CancellationToken cancellationToken)
    {
        if (!OperatingSystem.IsLinux())
            return new AgentSystemdTelemetry("not-applicable", []);
        if (!Directory.Exists("/run/systemd/system"))
            return new AgentSystemdTelemetry("not-detected", []);

        var executable = SystemctlPaths.FirstOrDefault(File.Exists);
        if (executable is null)
            return new AgentSystemdTelemetry("unavailable", []);

        using var process = new Process
        {
            StartInfo = new ProcessStartInfo
            {
                FileName = executable,
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            }
        };
        foreach (var argument in new[]
        {
            "list-units", "--type=service", "--state=running", "--no-legend", "--no-pager"
        })
            process.StartInfo.ArgumentList.Add(argument);

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(3));
        try
        {
            if (!process.Start())
                return new AgentSystemdTelemetry("unavailable", []);
            var outputTask = process.StandardOutput.ReadToEndAsync(timeout.Token);
            var errorTask = process.StandardError.ReadToEndAsync(timeout.Token);
            await process.WaitForExitAsync(timeout.Token);
            var output = await outputTask;
            _ = await errorTask;
            if (process.ExitCode != 0)
                return new AgentSystemdTelemetry("unavailable", []);

            var services = output.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries)
                .Select(line => line.Split(' ', StringSplitOptions.RemoveEmptyEntries))
                .Where(columns => columns.Length >= 4 &&
                    columns[0].EndsWith(".service", StringComparison.Ordinal))
                .Select(columns => columns[0])
                .Where(unit => unit.Length <= 128)
                .Distinct(StringComparer.Ordinal)
                .Take(MaximumRunningServices)
                .ToArray();
            return new AgentSystemdTelemetry("available", services);
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            TryKill(process);
            return new AgentSystemdTelemetry("timeout", []);
        }
        catch (OperationCanceledException)
        {
            TryKill(process);
            throw;
        }
        catch (Exception exception) when (
            exception is InvalidOperationException or System.ComponentModel.Win32Exception or IOException)
        {
            TryKill(process);
            return new AgentSystemdTelemetry("unavailable", []);
        }
    }

    private static void TryKill(Process process)
    {
        try { if (!process.HasExited) process.Kill(entireProcessTree: true); }
        catch (InvalidOperationException) { }
        catch (System.ComponentModel.Win32Exception) { }
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    private struct MemoryStatusEx
    {
        public uint Length;
        public uint MemoryLoad;
        public ulong TotalPhysical;
        public ulong AvailablePhysical;
        public ulong TotalPageFile;
        public ulong AvailablePageFile;
        public ulong TotalVirtual;
        public ulong AvailableVirtual;
        public ulong AvailableExtendedVirtual;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GlobalMemoryStatusEx(ref MemoryStatusEx buffer);
}
