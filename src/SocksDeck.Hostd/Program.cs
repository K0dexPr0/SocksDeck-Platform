using System.Diagnostics;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace SocksDeck.Hostd;

internal sealed record HostdRequest(string Operation, string? Unit);
internal sealed record HostdServiceStatus(
    string Unit,
    string Description,
    string LoadState,
    string ActiveState,
    string SubState,
    string UnitFileState);
internal sealed record HostdResponse(
    bool Success,
    string? Error = null,
    HostdServiceStatus? Service = null,
    IReadOnlyList<HostdServiceStatus>? Services = null);

internal static class Program
{
    private const string DefaultSocketPath = "/run/socksdeck-hostd/control.sock";
    private const int MaximumRequestBytes = 4096;
    private static readonly TimeSpan CommandTimeout = TimeSpan.FromSeconds(15);
    private static readonly SemaphoreSlim OperationGate = new(1, 1);

    private static readonly HashSet<string> ReadableUnits = new(StringComparer.Ordinal)
    {
        "socksdeck-api.service",
        "socksdeck-agent.service",
        "caddy.service",
        "postgresql.service",
        "3proxy.service",
        "xray.service",
        "sing-box.service"
    };

    private static readonly HashSet<string> MutableUnits = new(StringComparer.Ordinal)
    {
        "socksdeck-agent.service",
        "3proxy.service",
        "xray.service",
        "sing-box.service"
    };

    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        MaxDepth = 4,
        UnmappedMemberHandling = JsonUnmappedMemberHandling.Disallow
    };

    public static async Task<int> Main(string[] args)
    {
        if (args.Length == 1 && args[0] == "--self-test")
            return RunSelfTests();

        if (!OperatingSystem.IsLinux())
        {
            Console.Error.WriteLine("error=linux_required");
            return 2;
        }

        var socketPath = Environment.GetEnvironmentVariable("SOCKSDECK_HOSTD_SOCKET");
        if (string.IsNullOrWhiteSpace(socketPath))
            socketPath = DefaultSocketPath;
        var socketDirectory = Path.GetDirectoryName(socketPath);
        if (string.IsNullOrWhiteSpace(socketDirectory))
        {
            Console.Error.WriteLine("error=invalid_socket_path");
            return 2;
        }

        Directory.CreateDirectory(socketDirectory);
        if (File.Exists(socketPath))
        {
            Console.Error.WriteLine("error=socket_path_already_exists");
            return 3;
        }

        using var shutdown = new CancellationTokenSource();
        using var sigterm = PosixSignalRegistration.Create(PosixSignal.SIGTERM, context =>
        {
            context.Cancel = true;
            shutdown.Cancel();
        });
        using var sigint = PosixSignalRegistration.Create(PosixSignal.SIGINT, context =>
        {
            context.Cancel = true;
            shutdown.Cancel();
        });

        using var listener = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
        listener.Bind(new UnixDomainSocketEndPoint(socketPath));
        File.SetUnixFileMode(socketPath,
            UnixFileMode.UserRead | UnixFileMode.UserWrite |
            UnixFileMode.GroupRead | UnixFileMode.GroupWrite);
        listener.Listen(32);
        Console.WriteLine("status=ready socket=" + socketPath);

        try
        {
            while (!shutdown.IsCancellationRequested)
            {
                Socket client;
                try
                {
                    client = await listener.AcceptAsync(shutdown.Token);
                }
                catch (OperationCanceledException) when (shutdown.IsCancellationRequested)
                {
                    break;
                }
                _ = HandleClientSafelyAsync(client, shutdown.Token);
            }
        }
        finally
        {
            try { File.Delete(socketPath); }
            catch (IOException) { }
        }

        return 0;
    }

    private static int RunSelfTests()
    {
        Check(ReadableUnits.Contains("socksdeck-api.service"), "core API service is readable");
        Check(!MutableUnits.Contains("socksdeck-api.service"), "API service cannot be stopped through hostd");
        Check(!MutableUnits.Contains("postgresql.service"), "database service cannot be stopped through hostd");
        Check(!MutableUnits.Contains("caddy.service"), "management ingress cannot be stopped through hostd");
        Check(MutableUnits.Contains("xray.service"), "Xray service is in the mutation allowlist");
        Check(MutableUnits.Contains("sing-box.service"), "sing-box service is in the mutation allowlist");
        Check(MutableUnits.Contains("3proxy.service"), "3proxy service is in the mutation allowlist");
        Check(!ReadableUnits.Contains("ssh.service"), "arbitrary system services are not exposed");
        Check(!MutableUnits.Contains("ssh.service"), "arbitrary system services cannot be mutated");
        Console.WriteLine("SocksDeck Hostd allowlist self-tests passed.");
        return 0;
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException("Hostd self-test failed: " + description);
    }

    private static async Task HandleClientSafelyAsync(Socket client, CancellationToken stoppingToken)
    {
        using (client)
        using (var stream = new NetworkStream(client, ownsSocket: false))
        {
            try
            {
                var line = await ReadBoundedLineAsync(stream, stoppingToken);
                if (line is null)
                    return;

                HostdResponse response;
                try
                {
                    var request = JsonSerializer.Deserialize<HostdRequest>(line, JsonOptions);
                    response = request is null
                        ? new HostdResponse(false, "invalid_request")
                        : await HandleRequestAsync(request, stoppingToken);
                }
                catch (JsonException)
                {
                    response = new HostdResponse(false, "invalid_request");
                }

                var bytes = Encoding.UTF8.GetBytes(
                    JsonSerializer.Serialize(response, JsonOptions) + "\n");
                await stream.WriteAsync(bytes, stoppingToken);
                await stream.FlushAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                // Normal service shutdown.
            }
            catch (Exception exception)
            {
                Console.Error.WriteLine("hostd_request_failed=" + exception.GetType().Name);
            }
        }
    }

    private static async Task<string?> ReadBoundedLineAsync(
        NetworkStream stream, CancellationToken cancellationToken)
    {
        using var buffer = new MemoryStream();
        var oneByte = new byte[1];
        while (buffer.Length <= MaximumRequestBytes)
        {
            var read = await stream.ReadAsync(oneByte.AsMemory(), cancellationToken);
            if (read == 0)
                return buffer.Length == 0 ? null : null;
            if (oneByte[0] == (byte)'\n')
                return Encoding.UTF8.GetString(buffer.ToArray());
            if (oneByte[0] != (byte)'\r')
                buffer.WriteByte(oneByte[0]);
        }

        return null;
    }

    private static async Task<HostdResponse> HandleRequestAsync(
        HostdRequest request, CancellationToken cancellationToken)
    {
        if (request.Operation == "list")
        {
            if (request.Unit is not null)
                return new HostdResponse(false, "unit_not_allowed_for_list");
            var statuses = new List<HostdServiceStatus>();
            foreach (var unit in ReadableUnits.OrderBy(unit => unit, StringComparer.Ordinal))
            {
                var status = await GetStatusAsync(unit, cancellationToken);
                statuses.Add(status);
            }
            return new HostdResponse(true, Services: statuses);
        }

        if (request.Unit is null || !ReadableUnits.Contains(request.Unit))
            return new HostdResponse(false, "service_not_allowlisted");

        if (request.Operation == "status")
        {
            var status = await GetStatusAsync(request.Unit, cancellationToken);
            return new HostdResponse(true, Service: status);
        }

        if (request.Operation is not ("start" or "stop" or "restart"))
            return new HostdResponse(false, "operation_not_allowlisted");
        if (!MutableUnits.Contains(request.Unit))
            return new HostdResponse(false, "service_mutation_not_allowlisted");

        await OperationGate.WaitAsync(cancellationToken);
        try
        {
            var mutation = await RunSystemctlAsync([request.Operation, request.Unit], cancellationToken);
            if (!mutation.Success)
                return new HostdResponse(false, "systemd_operation_failed");

            var updatedStatus = await GetStatusAsync(request.Unit, cancellationToken);
            return new HostdResponse(true, Service: updatedStatus);
        }
        finally
        {
            OperationGate.Release();
        }
    }

    private static async Task<HostdServiceStatus> GetStatusAsync(
        string unit, CancellationToken cancellationToken)
    {
        var result = await RunSystemctlAsync(
            ["show", "--no-pager", "--property=Id,Description,LoadState,ActiveState,SubState,UnitFileState", unit],
            cancellationToken);
        if (!result.Success)
            return new HostdServiceStatus(unit, string.Empty, "unavailable", "unknown", "unknown", "unknown");

        var values = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var line in result.StandardOutput.Split('\n', StringSplitOptions.RemoveEmptyEntries))
        {
            var separator = line.IndexOf('=');
            if (separator <= 0) continue;
            values[line[..separator]] = line[(separator + 1)..].TrimEnd('\r');
        }

        return new HostdServiceStatus(
            unit,
            values.GetValueOrDefault("Description", string.Empty),
            values.GetValueOrDefault("LoadState", "unknown"),
            values.GetValueOrDefault("ActiveState", "unknown"),
            values.GetValueOrDefault("SubState", "unknown"),
            values.GetValueOrDefault("UnitFileState", "unknown"));
    }

    private static async Task<CommandResult> RunSystemctlAsync(
        IReadOnlyList<string> arguments, CancellationToken cancellationToken)
    {
        using var process = new Process
        {
            StartInfo = new ProcessStartInfo
            {
                FileName = "/usr/bin/systemctl",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            }
        };
        foreach (var argument in arguments)
            process.StartInfo.ArgumentList.Add(argument);

        try
        {
            if (!process.Start())
                return new CommandResult(false, string.Empty, "process_start_failed");

            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            timeout.CancelAfter(CommandTimeout);
            var stdoutTask = process.StandardOutput.ReadToEndAsync(timeout.Token);
            var stderrTask = process.StandardError.ReadToEndAsync(timeout.Token);
            await process.WaitForExitAsync(timeout.Token);
            var stdout = await stdoutTask;
            var stderr = await stderrTask;
            return new CommandResult(process.ExitCode == 0, stdout, stderr);
        }
        catch (OperationCanceledException)
        {
            try { if (!process.HasExited) process.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { }
            return new CommandResult(false, string.Empty, "command_timeout");
        }
        catch (System.ComponentModel.Win32Exception)
        {
            return new CommandResult(false, string.Empty, "systemctl_unavailable");
        }
    }

    private sealed record CommandResult(bool Success, string StandardOutput, string StandardError);
}
