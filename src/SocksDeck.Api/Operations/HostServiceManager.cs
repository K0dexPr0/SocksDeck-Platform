using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace SocksDeck.Api.Operations;

public sealed record HostServiceStatus(
    string Service,
    string LoadState,
    string ActiveState,
    string SubState,
    string UnitFileState);

public sealed record HostServiceOperationResult(
    string Operation,
    HostServiceStatus Result);

internal sealed record HostServiceExecutorRequest(string Operation, string Service);
internal sealed record HostServiceExecutorResponse(
    bool Ok,
    string? Error,
    string? Detail,
    string? Operation,
    HostServiceStatus? Result);

public sealed class HostServiceManager(IConfiguration configuration)
{
    private static readonly Regex UnitPattern = new(
        "^[A-Za-z0-9][A-Za-z0-9_.@:-]*\\.service$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);
    private const int MaximumServices = 64;
    private const int MaximumResponseCharacters = 8192;
    private readonly string _allowlistPath =
        configuration["SocksDeck:Host:ManagedServicesAllowlist"] ??
        "/etc/socksdeck/managed-services.allowlist";
    private readonly string _socketPath =
        configuration["SocksDeck:Host:ExecutorSocket"] ??
        "/run/socksdeck-hostctl.sock";

    public bool IsConfigured =>
        OperatingSystem.IsLinux() &&
        File.Exists(_allowlistPath) &&
        File.Exists(_socketPath);

    public IReadOnlyList<string> GetAllowedServices()
    {
        if (!OperatingSystem.IsLinux() || !File.Exists(_allowlistPath))
            return [];
        try
        {
            return File.ReadLines(_allowlistPath)
                .Select(line => line.Trim())
                .Where(line => line.Length > 0 && !line.StartsWith('#') &&
                    line.Length <= 160 && UnitPattern.IsMatch(line))
                .Distinct(StringComparer.Ordinal)
                .Take(MaximumServices)
                .OrderBy(line => line, StringComparer.Ordinal)
                .ToArray();
        }
        catch (Exception exception) when (
            exception is IOException or UnauthorizedAccessException)
        {
            throw new HostServiceExecutorUnavailableException();
        }
    }

    public async Task<IReadOnlyList<HostServiceStatus>> ListAsync(
        CancellationToken cancellationToken = default)
    {
        var services = GetAllowedServices();
        var result = new List<HostServiceStatus>(services.Count);
        foreach (var service in services)
        {
            var response = await SendAsync("status", service, cancellationToken);
            result.Add(response.Result!);
        }
        return result;
    }

    public async Task<HostServiceOperationResult> ExecuteAsync(
        string operation, string service, CancellationToken cancellationToken = default)
    {
        if (operation is not ("start" or "stop" or "restart"))
            throw new ArgumentException("The requested host service operation is not allowed.", nameof(operation));
        if (!GetAllowedServices().Contains(service, StringComparer.Ordinal))
            throw new ArgumentException("The service is not in the administrator allowlist.", nameof(service));

        var response = await SendAsync(operation, service, cancellationToken);
        return new HostServiceOperationResult(operation, response.Result!);
    }

    private async Task<HostServiceExecutorResponse> SendAsync(
        string operation, string service, CancellationToken cancellationToken)
    {
        if (!OperatingSystem.IsLinux() || !File.Exists(_socketPath))
            throw new HostServiceExecutorUnavailableException();

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(20));
        try
        {
            using var socket = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
            await socket.ConnectAsync(new UnixDomainSocketEndPoint(_socketPath), timeout.Token);
            await using var stream = new NetworkStream(socket, ownsSocket: false);
            var request = JsonSerializer.SerializeToUtf8Bytes(
                new HostServiceExecutorRequest(operation, service));
            await stream.WriteAsync(request, timeout.Token);
            await stream.WriteAsync(new byte[] { (byte)'\n' }, timeout.Token);
            await stream.FlushAsync(timeout.Token);

            using var reader = new StreamReader(stream, Encoding.UTF8, leaveOpen: true);
            var line = await reader.ReadLineAsync(timeout.Token);
            if (string.IsNullOrWhiteSpace(line) || line.Length > MaximumResponseCharacters)
                throw new HostServiceExecutorException("The privileged executor returned an invalid response.");

            var response = JsonSerializer.Deserialize<HostServiceExecutorResponse>(
                line, new JsonSerializerOptions { PropertyNameCaseInsensitive = true });
            if (response is null)
                throw new HostServiceExecutorException("The privileged executor returned an empty response.");
            if (!response.Ok)
                throw new HostServiceOperationFailedException(
                    response.Error ?? "host_service_operation_failed",
                    response.Detail ?? "The host service operation was rejected.");
            if (response.Result is null)
                throw new HostServiceExecutorException("The privileged executor omitted service status.");
            return response;
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new HostServiceExecutorException("The host service executor timed out.");
        }
        catch (SocketException)
        {
            throw new HostServiceExecutorUnavailableException();
        }
        catch (IOException)
        {
            throw new HostServiceExecutorUnavailableException();
        }
        catch (JsonException)
        {
            throw new HostServiceExecutorException("The privileged executor returned malformed JSON.");
        }
    }
}

public sealed class HostServiceExecutorUnavailableException()
    : Exception("The restricted host service executor is unavailable.");

public sealed class HostServiceExecutorException(string message)
    : Exception(message);

public sealed class HostServiceOperationFailedException(string code, string message)
    : Exception(message)
{
    public string Code { get; } = code;
}
