using System.Diagnostics;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Net;
using System.Text.RegularExpressions;

namespace SocksDeck.Hostd;

internal sealed record HostdProxyListener(string Protocol, string ListenAddress, int Port);
internal sealed record HostdProxyClient(
    string Username, string PasswordHash, bool AllowSocks5, bool AllowHttpConnect,
    long CounterIndex, long? DailyQuotaMb);
internal sealed record HostdRequest(
    string Operation, string? Unit,
    IReadOnlyList<HostdProxyListener>? Listeners = null,
    IReadOnlyList<HostdProxyClient>? Clients = null);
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
    private const int MaximumRequestBytes = 256 * 1024;
    private static readonly TimeSpan CommandTimeout = TimeSpan.FromSeconds(15);
    private static readonly SemaphoreSlim OperationGate = new(1, 1);
    private const string ThreeProxyConfigPath = "/etc/socksdeck-proxy/3proxy.cfg";
    private static readonly Regex UsernamePattern = new(
        "^[A-Za-z0-9_.-]{3,64}$", RegexOptions.CultureInvariant | RegexOptions.Compiled);
    private static readonly Regex PasswordHashPattern = new(
        "^CR:\\$3\\$[A-Za-z0-9]{1,64}\\$[./0-9A-Za-z]{22}$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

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
        if (args.Length == 4 && args[0] == "--emit-test-config")
        {
            if (!PasswordHashPattern.IsMatch(args[1]) ||
                !int.TryParse(args[2], out var socksPort) ||
                !int.TryParse(args[3], out var httpPort) ||
                socksPort is < 1024 or > 65535 || httpPort is < 1024 or > 65535 ||
                socksPort == httpPort)
                return 64;
            var testListeners = new[]
            {
                new HostdProxyListener("socks5", "127.0.0.1", socksPort),
                new HostdProxyListener("http_connect", "127.0.0.1", httpPort)
            };
            var testClients = new[]
            {
                new HostdProxyClient("socksdeck-test", args[1], true, true, 1, 100)
            };
            Console.Write(Build3ProxyConfiguration(testListeners, testClients));
            return 0;
        }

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
        Check(UsernamePattern.IsMatch("proxy_user-01"), "proxy usernames are constrained");
        Check(!UsernamePattern.IsMatch("proxy user"), "proxy usernames reject whitespace");
        Check(!UsernamePattern.IsMatch("proxy;stop"), "proxy usernames reject directive injection");
        Check(PasswordHashPattern.IsMatch("CR:$3$0123456789abcdef$./0123456789ABCDEFGHIJ"), "3proxy CR hashes are accepted");
        Check(!PasswordHashPattern.IsMatch("CR:$3$salt$hash\nproxy -p1"), "config directive injection is rejected");
        var sampleConfig = Build3ProxyConfiguration(
            [new HostdProxyListener("socks5", "127.0.0.1", 39081),
             new HostdProxyListener("http_connect", "127.0.0.1", 39082)],
            [new HostdProxyClient("proxy_user", "CR:$3$0123456789abcdef$./0123456789ABCDEFGHIJ",
                true, true, 1, 100)]);
        Check(sampleConfig.Contains("auth strong", StringComparison.Ordinal),
            "proxy configuration requires strong authentication");
        Check(sampleConfig.Contains("socks -u2 -p39081", StringComparison.Ordinal),
            "SOCKS5 configuration enforces username/password authentication");
        Check(sampleConfig.Contains("proxy -p39082", StringComparison.Ordinal),
            "HTTP CONNECT listener is generated");
        Check(sampleConfig.Contains("countall 1 D 100 proxy_user", StringComparison.Ordinal),
            "daily traffic quota is emitted");
        Check(!sampleConfig.Contains("cleartext", StringComparison.OrdinalIgnoreCase),
            "proxy config does not contain cleartext passwords");
        Console.WriteLine("SocksDeck Hostd allowlist and proxy config self-tests passed.");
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
        if (request.Operation == "apply3proxy")
            return await Apply3ProxyConfigurationAsync(request, cancellationToken);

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

    private static async Task<HostdResponse> Apply3ProxyConfigurationAsync(
        HostdRequest request, CancellationToken cancellationToken)
    {
        var listeners = request.Listeners;
        var clients = request.Clients;
        if (request.Unit is not null || listeners is null || clients is null ||
            listeners.Count > 16 || clients.Count > 500)
            return new HostdResponse(false, "invalid_proxy_configuration");

        var ports = new HashSet<int>();
        var normalizedListeners = new List<HostdProxyListener>(listeners.Count);
        foreach (var listener in listeners)
        {
            if (listener.Protocol is not ("socks5" or "http_connect") ||
                listener.Port is < 1024 or > 65535 ||
                !ports.Add(listener.Port) ||
                !IPAddress.TryParse(listener.ListenAddress, out var address) ||
                IsInvalidListenAddress(address))
                return new HostdResponse(false, "invalid_proxy_listener");

            normalizedListeners.Add(listener with { ListenAddress = address.ToString() });
        }

        var usernames = new HashSet<string>(StringComparer.Ordinal);
        var counterIndexes = new HashSet<long>();
        foreach (var client in clients)
        {
            if (!UsernamePattern.IsMatch(client.Username) ||
                !usernames.Add(client.Username) ||
                !PasswordHashPattern.IsMatch(client.PasswordHash) ||
                (!client.AllowSocks5 && !client.AllowHttpConnect) ||
                client.CounterIndex <= 0 || !counterIndexes.Add(client.CounterIndex) ||
                (client.DailyQuotaMb.HasValue && client.DailyQuotaMb.Value is < 1 or > 1000000))
                return new HostdResponse(false, "invalid_proxy_client");
        }

        var config = Build3ProxyConfiguration(normalizedListeners, clients);
        var configDirectory = Path.GetDirectoryName(ThreeProxyConfigPath)!;
        if (!Directory.Exists(configDirectory))
            return new HostdResponse(false, "proxy_config_directory_missing");

        var current = await GetStatusAsync("3proxy.service", cancellationToken);
        if (current.LoadState != "loaded")
            return new HostdResponse(false, "proxy_engine_not_installed");

        var oldConfigExists = File.Exists(ThreeProxyConfigPath);
        var oldConfig = oldConfigExists
            ? await File.ReadAllTextAsync(ThreeProxyConfigPath, cancellationToken)
            : null;
        var hasConfiguredListeners = listeners.Count > 0 && clients.Count > 0 &&
            listeners.Any(listener => clients.Any(client =>
                listener.Protocol == "socks5" ? client.AllowSocks5 : client.AllowHttpConnect));

        if (oldConfigExists && string.Equals(oldConfig, config, StringComparison.Ordinal))
        {
            if (!hasConfiguredListeners)
            {
                if (current.ActiveState == "active")
                {
                    var stopExisting = await RunSystemctlAsync(["disable", "--now", "3proxy.service"], cancellationToken);
                    return stopExisting.Success
                        ? new HostdResponse(true, Service: await GetStatusAsync("3proxy.service", cancellationToken))
                        : new HostdResponse(false, "proxy_service_stop_failed");
                }
                return new HostdResponse(true, Service: current);
            }

            if (current.ActiveState == "active")
                return new HostdResponse(true, Service: current);
        }

        var tempPath = ThreeProxyConfigPath + ".tmp." + Guid.NewGuid().ToString("N");
        try
        {
            await File.WriteAllTextAsync(tempPath, config, new UTF8Encoding(false), cancellationToken);
            File.SetUnixFileMode(tempPath,
                UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.GroupRead);
            File.Move(tempPath, ThreeProxyConfigPath, overwrite: true);

            if (!hasConfiguredListeners)
            {
                var stop = await RunSystemctlAsync(["disable", "--now", "3proxy.service"], cancellationToken);
                return stop.Success
                    ? new HostdResponse(true, Service: await GetStatusAsync("3proxy.service", cancellationToken))
                    : new HostdResponse(false, "proxy_service_stop_failed");
            }

            var operation = current.ActiveState == "active"
                ? new[] { "restart", "3proxy.service" }
                : new[] { "enable", "--now", "3proxy.service" };
            var result = await RunSystemctlAsync(operation, cancellationToken);
            if (result.Success)
            {
                for (var attempt = 0; attempt < 10; attempt++)
                {
                    var status = await GetStatusAsync("3proxy.service", cancellationToken);
                    if (status.ActiveState == "active")
                        return new HostdResponse(true, Service: status);
                    await Task.Delay(TimeSpan.FromSeconds(1), cancellationToken);
                }
            }

            if (oldConfigExists && oldConfig is not null)
            {
                await File.WriteAllTextAsync(ThreeProxyConfigPath, oldConfig, new UTF8Encoding(false), cancellationToken);
                File.SetUnixFileMode(ThreeProxyConfigPath,
                    UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.GroupRead);
                await RunSystemctlAsync(["restart", "3proxy.service"], cancellationToken);
            }
            else
            {
                File.Delete(ThreeProxyConfigPath);
                await RunSystemctlAsync(["disable", "--now", "3proxy.service"], cancellationToken);
            }

            return new HostdResponse(false, "proxy_service_start_failed");
        }
        finally
        {
            try { File.Delete(tempPath); }
            catch (IOException) { }
        }
    }

    private static bool IsInvalidListenAddress(IPAddress address)
    {
        if (address.IsIPv4MappedToIPv6 || address.IsIPv6Multicast)
            return true;

        var bytes = address.GetAddressBytes();
        return address.AddressFamily == AddressFamily.InterNetwork &&
            ((bytes[0] is >= 224 and <= 239) || bytes.All(value => value == 255));
    }

    private static string Build3ProxyConfiguration(
        IReadOnlyList<HostdProxyListener> listeners,
        IReadOnlyList<HostdProxyClient> clients)
    {
        var config = new StringBuilder();
        config.AppendLine("maxconn 1024");
        config.AppendLine("nscache 65536");
        config.AppendLine("timeouts 1 5 30 60 180 1800 15 60 15 5 5");
        config.AppendLine("log /var/log/socksdeck-proxy/3proxy.log D");
        config.AppendLine("counter /var/lib/socksdeck-proxy/counter.dat D /var/log/socksdeck-proxy/traffic-%Y%m%d.log");

        if (clients.Count == 0 || listeners.Count == 0)
            return config.ToString();

        config.Append("users");
        foreach (var client in clients)
            config.Append(" \"").Append(client.Username).Append(':')
                .Append(client.PasswordHash).Append('"');
        config.AppendLine();
        config.AppendLine("auth strong");

        foreach (var client in clients.Where(client => client.DailyQuotaMb.HasValue))
            config.Append("countall ").Append(client.CounterIndex).Append(" D ")
                .Append(client.DailyQuotaMb!.Value).Append(' ')
                .Append(client.Username).AppendLine(" * * * * * *");

        foreach (var listener in listeners)
        {
            var allowedClients = clients.Where(client =>
                listener.Protocol == "socks5" ? client.AllowSocks5 : client.AllowHttpConnect).ToArray();
            if (allowedClients.Length == 0)
                continue;

            var userList = string.Join(',', allowedClients.Select(client => client.Username));
            if (listener.Protocol == "socks5")
            {
                config.Append("allow ").Append(userList).AppendLine(" * * * CONNECT * *");
                config.AppendLine("deny * * * * * * *");
                config.Append("socks -u2 -p").Append(listener.Port)
                    .Append(" -i").AppendLine(listener.ListenAddress);
            }
            else
            {
                config.Append("allow ").Append(userList).AppendLine(" * * * HTTP_CONNECT * *");
                config.AppendLine("deny * * * * * * *");
                config.Append("proxy -p").Append(listener.Port)
                    .Append(" -i").AppendLine(listener.ListenAddress);
            }
            config.AppendLine("flush");
        }

        return config.ToString();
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
