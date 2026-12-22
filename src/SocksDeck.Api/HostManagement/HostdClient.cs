using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace SocksDeck.Api.HostManagement;

public sealed record HostServiceStatus(
    string Unit,
    string Description,
    string LoadState,
    string ActiveState,
    string SubState,
    string UnitFileState);

public sealed record HostServiceResponse(
    bool Success,
    string? Error = null,
    HostServiceStatus? Service = null,
    IReadOnlyList<HostServiceStatus>? Services = null);

public sealed record HostProxyListener(string Protocol, string ListenAddress, int Port);
public sealed record HostProxyClient(
    string Username, string PasswordHash, bool AllowSocks5, bool AllowHttpConnect,
    long CounterIndex, long? DailyQuotaMb);

public sealed class HostdClient(IConfiguration configuration)
{
    private const int MaximumRequestBytes = 256 * 1024;
    private const int MaximumResponseBytes = 16 * 1024;
    private static readonly TimeSpan RequestTimeout = TimeSpan.FromSeconds(18);
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        MaxDepth = 4
    };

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

    public bool IsStandalone => string.Equals(
        configuration["SocksDeck:Deployment:Mode"], "standalone", StringComparison.OrdinalIgnoreCase);

    private string SocketPath => configuration["SocksDeck:Hostd:SocketPath"] ??
        "/run/socksdeck-hostd/control.sock";

    public static bool IsReadableUnit(string unit) => ReadableUnits.Contains(unit);
    public static bool IsMutableUnit(string unit) => MutableUnits.Contains(unit);

    public Task<HostServiceResponse> ListAsync(CancellationToken cancellationToken = default) =>
        SendAsync("list", null, cancellationToken);

    public Task<HostServiceResponse> StatusAsync(
        string unit, CancellationToken cancellationToken = default) =>
        SendAsync("status", unit, cancellationToken);

    public Task<HostServiceResponse> OperateAsync(
        string operation, string unit, CancellationToken cancellationToken = default) =>
        SendAsync(operation, unit, cancellationToken);

    public Task<HostServiceResponse> Apply3ProxyConfigAsync(
        IReadOnlyList<HostProxyListener> listeners,
        IReadOnlyList<HostProxyClient> clients,
        CancellationToken cancellationToken = default) =>
        SendAsync("apply3proxy", null, cancellationToken, listeners, clients);

    private async Task<HostServiceResponse> SendAsync(
        string operation, string? unit, CancellationToken cancellationToken,
        IReadOnlyList<HostProxyListener>? listeners = null,
        IReadOnlyList<HostProxyClient>? clients = null)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(RequestTimeout);

        using var socket = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
        await socket.ConnectAsync(new UnixDomainSocketEndPoint(SocketPath), timeout.Token);
        await using var stream = new NetworkStream(socket, ownsSocket: false);

        var request = JsonSerializer.SerializeToUtf8Bytes(
            new HostdRequest(operation, unit, listeners, clients), JsonOptions);
        if (request.Length > MaximumRequestBytes)
            throw new InvalidOperationException("The host operation request exceeds its size limit.");

        var requestLine = new byte[request.Length + 1];
        request.CopyTo(requestLine, 0);
        requestLine[^1] = (byte)'\n';
        await stream.WriteAsync(requestLine, timeout.Token);
        await stream.FlushAsync(timeout.Token);

        using var responseBuffer = new MemoryStream();
        var oneByte = new byte[1];
        while (responseBuffer.Length <= MaximumResponseBytes)
        {
            var read = await stream.ReadAsync(oneByte.AsMemory(), timeout.Token);
            if (read == 0)
                throw new IOException("The host operations broker closed the response stream.");
            if (oneByte[0] == (byte)'\n')
                break;
            if (oneByte[0] != (byte)'\r')
                responseBuffer.WriteByte(oneByte[0]);
        }

        if (responseBuffer.Length == 0 || responseBuffer.Length > MaximumResponseBytes)
            throw new IOException("The host operations broker returned an invalid response size.");

        try
        {
            var response = JsonSerializer.Deserialize<HostServiceResponse>(
                responseBuffer.ToArray(), JsonOptions);
            return response ?? throw new IOException("The host operations broker returned an empty response.");
        }
        catch (JsonException exception)
        {
            throw new IOException("The host operations broker returned an invalid response.", exception);
        }
    }

    private sealed record HostdRequest(
        string Operation, string? Unit,
        IReadOnlyList<HostProxyListener>? Listeners,
        IReadOnlyList<HostProxyClient>? Clients);
}
