using System.Data.Common;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.DataProtection;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Operations;

public sealed record XrayVlessClientConfig(string Id, string Email);
public sealed record SingBoxShadowsocksUserConfig(string Name, string Password);

public sealed record ProtocolEngineApplyResult(
    bool Active,
    bool Changed,
    int Port,
    int ConfiguredClients,
    string? PublicKey,
    string? ShortId,
    string? ServerName,
    string? ServerPassword);

internal sealed record ProtocolEngineExecutorRequest(
    string Operation,
    int? Port = null,
    IReadOnlyList<XrayVlessClientConfig>? Clients = null,
    IReadOnlyList<SingBoxShadowsocksUserConfig>? Users = null);

internal sealed record ProtocolEngineExecutorResponse(
    bool Ok,
    string? Error,
    ProtocolEngineApplyResult? Result);

public sealed class ProtocolEngineExecutor(IConfiguration configuration)
{
    private const int MaximumRequestBytes = 1024 * 1024;
    private const int MaximumResponseCharacters = 8192;
    private readonly string _socketPath =
        configuration["SocksDeck:ProtocolEngines:ExecutorSocket"] ??
        "/run/socksdeck-protocolctl.sock";

    public Task<ProtocolEngineApplyResult> ApplyXrayVlessAsync(
        IReadOnlyList<XrayVlessClientConfig> clients,
        int port,
        CancellationToken cancellationToken = default) =>
        SendAsync(new ProtocolEngineExecutorRequest("apply-xray-vless", Port: port, Clients: clients),
            cancellationToken);

    public Task<ProtocolEngineApplyResult> ApplySingBoxShadowsocksAsync(
        IReadOnlyList<SingBoxShadowsocksUserConfig> users,
        int port,
        CancellationToken cancellationToken = default) =>
        SendAsync(new ProtocolEngineExecutorRequest("apply-singbox-shadowsocks", Port: port, Users: users),
            cancellationToken);

    private async Task<ProtocolEngineApplyResult> SendAsync(
        ProtocolEngineExecutorRequest request, CancellationToken cancellationToken)
    {
        if (!OperatingSystem.IsLinux() || !File.Exists(_socketPath))
            throw new ProtocolEngineExecutorUnavailableException();

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(90));
        try
        {
            var payload = JsonSerializer.SerializeToUtf8Bytes(
                request, new JsonSerializerOptions(JsonSerializerDefaults.Web)
                { DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull });
            if (payload.Length > MaximumRequestBytes)
                throw new ProtocolEngineExecutorException("Protocol engine request exceeds its size limit.");

            using var socket = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
            await socket.ConnectAsync(new UnixDomainSocketEndPoint(_socketPath), timeout.Token);
            await using var stream = new NetworkStream(socket, ownsSocket: false);
            await stream.WriteAsync(payload, timeout.Token);
            await stream.WriteAsync(new byte[] { (byte)'\n' }, timeout.Token);
            await stream.FlushAsync(timeout.Token);

            using var reader = new StreamReader(stream, Encoding.UTF8, leaveOpen: true);
            var line = await reader.ReadLineAsync(timeout.Token);
            if (string.IsNullOrWhiteSpace(line) || line.Length > MaximumResponseCharacters)
                throw new ProtocolEngineExecutorException("Protocol engine executor returned an invalid response.");

            var response = JsonSerializer.Deserialize<ProtocolEngineExecutorResponse>(
                line, new JsonSerializerOptions(JsonSerializerDefaults.Web)
                { PropertyNameCaseInsensitive = true });
            if (response is null)
                throw new ProtocolEngineExecutorException("Protocol engine executor returned an empty response.");
            if (!response.Ok)
                throw new ProtocolEngineExecutorException(response.Error ?? "Protocol engine operation rejected.");
            return response.Result ??
                throw new ProtocolEngineExecutorException("Protocol engine executor omitted its result.");
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new ProtocolEngineExecutorException("Protocol engine executor timed out.");
        }
        catch (SocketException)
        {
            throw new ProtocolEngineExecutorUnavailableException();
        }
        catch (IOException)
        {
            throw new ProtocolEngineExecutorUnavailableException();
        }
        catch (JsonException)
        {
            throw new ProtocolEngineExecutorException("Protocol engine executor returned malformed JSON.");
        }
    }
}

public sealed record ProtocolClientRecord(
    Guid ProtocolClientId,
    string Engine,
    string Protocol,
    string DisplayName,
    string ClientName,
    bool IsEnabled,
    DateTimeOffset? ExpiresAt,
    DateTimeOffset CreatedAt,
    DateTimeOffset? LastRotatedAt);

public sealed record ProtocolClientCreated(
    ProtocolClientRecord Client,
    string Credential);

public sealed record ProtocolClientShareLink(
    ProtocolClientRecord Client,
    string ShareLink);

public sealed record ProtocolEngineRuntimeInfo(
    ProtocolEngineApplyResult Xray,
    ProtocolEngineApplyResult SingBox);

public sealed class ProtocolEngineService
{
    private const string VlessProtocol = "vless-reality";
    private const string ShadowsocksProtocol = "shadowsocks-2022";
    private const string ShadowsocksMethod = "2022-blake3-aes-128-gcm";
    private const long MaximumActiveClients = 1000;
    public const int DefaultXrayPort = 8443;
    public const int DefaultSingBoxPort = 8388;
    private static readonly Regex DisplayNamePattern = new(
        "^[A-Za-z0-9][A-Za-z0-9_.-]{2,47}$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);
    private static readonly Regex PublicHostPattern = new(
        "^(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\\.)+[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    private readonly ISocksDeckDbConnectionFactory _connections;
    private readonly ProtocolEngineExecutor _executor;
    private readonly IDataProtector _protector;
    private readonly string _publicHost;
    private readonly SemaphoreSlim _reconcileGate = new(1, 1);

    /// <summary>Configured public Xray VLESS/REALITY listener port.</summary>
    public int XrayPort { get; }

    /// <summary>Configured public sing-box Shadowsocks listener port.</summary>
    public int SingBoxPort { get; }

    public ProtocolEngineService(
        ISocksDeckDbConnectionFactory connections,
        ProtocolEngineExecutor executor,
        IDataProtectionProvider dataProtection,
        IConfiguration configuration)
    {
        _connections = connections;
        _executor = executor;
        _protector = dataProtection.CreateProtector("SocksDeck.ProtocolClientCredential.v1");
        _publicHost = configuration["SocksDeck:PublicHost"]?.Trim() ?? string.Empty;
        if (!PublicHostPattern.IsMatch(_publicHost))
            _publicHost = string.Empty;
        XrayPort = ReadPort(configuration, "SocksDeck:ProtocolEngines:XrayPort", DefaultXrayPort);
        SingBoxPort = ReadPort(configuration, "SocksDeck:ProtocolEngines:SingBoxPort", DefaultSingBoxPort);
        if (XrayPort == SingBoxPort)
            throw new InvalidOperationException("The Xray and sing-box protocol ports must differ.");
    }

    private static int ReadPort(IConfiguration configuration, string key, int fallback)
    {
        var raw = configuration[key];
        if (string.IsNullOrWhiteSpace(raw))
            return fallback;
        if (!int.TryParse(raw, out var port) || port is < 1024 or > 65535)
            throw new InvalidOperationException($"Configuration value {key} must be a TCP port between 1024 and 65535.");
        return port;
    }

    public async Task<IReadOnlyList<ProtocolClientRecord>> ListAsync(
        TenantDatabaseSession session, CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT protocol_client_id, engine, protocol, display_name, client_name,
                   is_enabled, expires_at, created_at, last_rotated_at
              FROM public.socksdeck_protocol_clients
             ORDER BY created_at DESC;
            """;
        var result = new List<ProtocolClientRecord>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
            result.Add(ReadClient(reader));
        return result;
    }

    public Task<ProtocolClientCreated> CreateVlessClientAsync(
        TenantDatabaseSession session, string displayName, DateTimeOffset? expiresAt,
        CancellationToken cancellationToken = default) =>
        CreateClientAsync(session, "xray", VlessProtocol, displayName,
            Guid.NewGuid().ToString("D"), expiresAt, cancellationToken);

    public Task<ProtocolClientCreated> CreateShadowsocksClientAsync(
        TenantDatabaseSession session, string displayName, DateTimeOffset? expiresAt,
        CancellationToken cancellationToken = default) =>
        CreateClientAsync(session, "sing-box", ShadowsocksProtocol, displayName,
            Convert.ToBase64String(RandomNumberGenerator.GetBytes(16)), expiresAt, cancellationToken);

    private async Task<ProtocolClientCreated> CreateClientAsync(
        TenantDatabaseSession session, string engine, string protocol,
        string displayName, string credential, DateTimeOffset? expiresAt,
        CancellationToken cancellationToken)
    {
        ValidateDisplayName(displayName);
        ValidateExpiry(expiresAt);
        await using (var capacityLock = session.Connection.CreateCommand())
        {
            capacityLock.Transaction = session.Transaction;
            capacityLock.CommandText = "SELECT pg_advisory_xact_lock(1397772110, 1);";
            await capacityLock.ExecuteNonQueryAsync(cancellationToken);
        }
        await using (var capacityCheck = session.Connection.CreateCommand())
        {
            capacityCheck.Transaction = session.Transaction;
            capacityCheck.CommandText = "SELECT count(*) FROM public.socksdeck_protocol_config_snapshot();";
            var activeCount = Convert.ToInt64(await capacityCheck.ExecuteScalarAsync(cancellationToken));
            if (activeCount >= MaximumActiveClients)
                throw new ProtocolClientCapacityException();
        }
        var clientName = session.Membership.Slug + "." + displayName;
        if (clientName.Length > 112)
            throw new ArgumentException("Generated protocol client name exceeds the supported length.");

        var clientId = Guid.NewGuid();
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            INSERT INTO public.socksdeck_protocol_clients (
                protocol_client_id, tenant_id, engine, protocol, display_name,
                client_name, credential_protected, is_enabled, expires_at
            ) VALUES (
                @id, @tenant, @engine, @protocol, @display,
                @client_name, @credential, TRUE, @expires
            )
            RETURNING protocol_client_id, engine, protocol, display_name, client_name,
                      is_enabled, expires_at, created_at, last_rotated_at;
            """;
        Add(command, "id", clientId);
        Add(command, "tenant", session.Membership.TenantId);
        Add(command, "engine", engine);
        Add(command, "protocol", protocol);
        Add(command, "display", displayName);
        Add(command, "client_name", clientName);
        Add(command, "credential", _protector.Protect(credential));
        Add(command, "expires", expiresAt.HasValue ? expiresAt.Value.ToUniversalTime() : DBNull.Value);
        var record = await ReadOneAsync(command, cancellationToken);
        return new ProtocolClientCreated(record, credential);
    }

    public async Task<ProtocolClientCreated> RotateCredentialAsync(
        TenantDatabaseSession session, Guid protocolClientId,
        CancellationToken cancellationToken = default)
    {
        var metadata = await GetMetadataAsync(session, protocolClientId, lockRow: true, cancellationToken: cancellationToken);
        if (metadata is null)
            throw new KeyNotFoundException("Protocol client not found.");
        var credential = metadata.Engine == "xray"
            ? Guid.NewGuid().ToString("D")
            : Convert.ToBase64String(RandomNumberGenerator.GetBytes(16));

        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            UPDATE public.socksdeck_protocol_clients
               SET credential_protected = @credential,
                   updated_at = now(),
                   last_rotated_at = now()
             WHERE protocol_client_id = @id
            RETURNING protocol_client_id, engine, protocol, display_name, client_name,
                      is_enabled, expires_at, created_at, last_rotated_at;
            """;
        Add(command, "credential", _protector.Protect(credential));
        Add(command, "id", protocolClientId);
        var record = await ReadOneAsync(command, cancellationToken);
        return new ProtocolClientCreated(record, credential);
    }

    public async Task<ProtocolClientRecord> UpdateExpiryAsync(
        TenantDatabaseSession session, Guid protocolClientId, DateTimeOffset expiresAt,
        CancellationToken cancellationToken = default)
    {
        ValidateExpiry(expiresAt);
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            UPDATE public.socksdeck_protocol_clients
               SET expires_at = @expires_at,
                   is_enabled = CASE
                       WHEN @expires_at IS NOT NULL AND @expires_at <= now() THEN FALSE
                       ELSE is_enabled
                   END,
                   updated_at = now()
             WHERE protocol_client_id = @id
            RETURNING protocol_client_id, engine, protocol, display_name, client_name,
                      is_enabled, expires_at, created_at, last_rotated_at;
            """;
        Add(command, "expires_at", expiresAt.ToUniversalTime());
        Add(command, "id", protocolClientId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new KeyNotFoundException("Protocol client not found.");
        return ReadClient(reader);
    }

    public async Task SetEnabledAsync(
        TenantDatabaseSession session, Guid protocolClientId, bool enabled,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            UPDATE public.socksdeck_protocol_clients
               SET is_enabled = @enabled, updated_at = now()
             WHERE protocol_client_id = @id
               AND (@enabled = FALSE OR expires_at IS NULL OR expires_at > now());
            """;
        Add(command, "enabled", enabled);
        Add(command, "id", protocolClientId);
        if (await command.ExecuteNonQueryAsync(cancellationToken) != 1)
            throw new KeyNotFoundException("Protocol client not found or its expiry has passed.");
    }

    public async Task<ProtocolClientShareLink> GetShareLinkAsync(
        TenantDatabaseSession session, Guid protocolClientId,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT engine, protocol, display_name, client_name,
                   credential_protected, is_enabled, expires_at, created_at, last_rotated_at
              FROM public.socksdeck_get_protocol_client_credential(@id);
            """;
        Add(command, "id", protocolClientId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new KeyNotFoundException("Protocol client not found.");
        var engine = reader.GetString(0);
        var protocol = reader.GetString(1);
        var displayName = reader.GetString(2);
        var clientName = reader.GetString(3);
        var protectedCredential = reader.GetString(4);
        var enabled = reader.GetBoolean(5);
        DateTimeOffset? expiry = reader.IsDBNull(6) ? null : reader.GetFieldValue<DateTimeOffset>(6);
        if (!enabled || (expiry.HasValue && expiry.Value <= DateTimeOffset.UtcNow))
            throw new InvalidOperationException("Protocol client is disabled or expired.");
        var credential = _protector.Unprotect(protectedCredential);
        var createdAt = reader.GetFieldValue<DateTimeOffset>(7);
        DateTimeOffset? lastRotatedAt = reader.IsDBNull(8) ? null : reader.GetFieldValue<DateTimeOffset>(8);
        var record = new ProtocolClientRecord(
            protocolClientId, engine, protocol, displayName, clientName,
            enabled, expiry, createdAt, lastRotatedAt);
        var runtime = await ReconcileAsync(cancellationToken);
        var serviceActive = engine == "xray" ? runtime.Xray.Active : runtime.SingBox.Active;
        if (!serviceActive)
            throw new ProtocolEngineServiceStoppedException();
        return new ProtocolClientShareLink(record, BuildShareLink(record, credential, runtime));
    }

    public async Task<ProtocolEngineRuntimeInfo> ReconcileAsync(
        CancellationToken cancellationToken = default)
    {
        await _reconcileGate.WaitAsync(cancellationToken);
        try
        {
            await using var connection = await _connections.OpenConnectionAsync(cancellationToken);
            await using var command = connection.CreateCommand();
            command.CommandText = """
                SELECT engine, protocol, client_name, credential_protected
                  FROM public.socksdeck_protocol_config_snapshot();
                """;
            var xray = new List<XrayVlessClientConfig>();
            var singBox = new List<SingBoxShadowsocksUserConfig>();
            await using (var reader = await command.ExecuteReaderAsync(cancellationToken))
            {
                while (await reader.ReadAsync(cancellationToken))
                {
                    var engine = reader.GetString(0);
                    var protocol = reader.GetString(1);
                    var clientName = reader.GetString(2);
                    var credential = _protector.Unprotect(reader.GetString(3));
                    if (engine == "xray" && protocol == VlessProtocol)
                        xray.Add(new XrayVlessClientConfig(credential, clientName));
                    else if (engine == "sing-box" && protocol == ShadowsocksProtocol)
                        singBox.Add(new SingBoxShadowsocksUserConfig(clientName, credential));
                    else
                        throw new InvalidOperationException("Unsupported protocol client record in configuration snapshot.");
                }
            }

            var xrayResult = await _executor.ApplyXrayVlessAsync(xray, XrayPort, cancellationToken);
            var singBoxResult = await _executor.ApplySingBoxShadowsocksAsync(singBox, SingBoxPort, cancellationToken);
            return new ProtocolEngineRuntimeInfo(xrayResult, singBoxResult);
        }
        finally
        {
            _reconcileGate.Release();
        }
    }

    public string BuildShareLink(
        ProtocolClientRecord client, string credential, ProtocolEngineRuntimeInfo runtime)
    {
        if (string.IsNullOrWhiteSpace(_publicHost))
            throw new InvalidOperationException("Public host is not configured for protocol share links.");

        if (client.Engine == "xray" && client.Protocol == VlessProtocol)
        {
            var info = runtime.Xray;
            if (string.IsNullOrWhiteSpace(info.PublicKey) ||
                string.IsNullOrWhiteSpace(info.ShortId) ||
                string.IsNullOrWhiteSpace(info.ServerName))
                throw new ProtocolEngineExecutorException("Xray REALITY public parameters are unavailable.");
            if (info.Port is < 1024 or > 65535)
                throw new ProtocolEngineExecutorException("Xray REALITY listener port is invalid.");
            return $"vless://{credential}@{_publicHost}:{info.Port}?type=tcp&encryption=none&security=reality" +
                $"&sni={Uri.EscapeDataString(info.ServerName)}&fp=chrome" +
                $"&pbk={Uri.EscapeDataString(info.PublicKey)}&sid={info.ShortId}&spx=%2F" +
                $"&flow=xtls-rprx-vision&support-x25519mlkem768=true#{Uri.EscapeDataString(client.DisplayName)}";
        }

        if (client.Engine == "sing-box" && client.Protocol == ShadowsocksProtocol)
        {
            if (string.IsNullOrWhiteSpace(runtime.SingBox.ServerPassword))
                throw new ProtocolEngineExecutorException("sing-box server password is unavailable.");
            if (runtime.SingBox.Port is < 1024 or > 65535)
                throw new ProtocolEngineExecutorException("sing-box Shadowsocks listener port is invalid.");
            var combinedPassword = runtime.SingBox.ServerPassword + ":" + credential;
            var encoded = Convert.ToBase64String(Encoding.UTF8.GetBytes(
                ShadowsocksMethod + ":" + combinedPassword)).TrimEnd('=')
                .Replace('+', '-').Replace('/', '_');
            return $"ss://{encoded}@{_publicHost}:{runtime.SingBox.Port}#{Uri.EscapeDataString(client.DisplayName)}";
        }

        throw new InvalidOperationException("Unsupported protocol client share-link format.");
    }

    public Task<ProtocolClientRecord?> GetClientAsync(
        TenantDatabaseSession session, Guid id, CancellationToken cancellationToken = default) =>
        GetMetadataAsync(session, id, lockRow: false, cancellationToken: cancellationToken);

    private async Task<ProtocolClientRecord?> GetMetadataAsync(
        TenantDatabaseSession session, Guid id, bool lockRow,
        CancellationToken cancellationToken)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT protocol_client_id, engine, protocol, display_name, client_name,
                   is_enabled, expires_at, created_at, last_rotated_at
              FROM public.socksdeck_protocol_clients
             WHERE protocol_client_id = @id
            """ + (lockRow ? " FOR UPDATE;" : ";");
        Add(command, "id", id);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        return await reader.ReadAsync(cancellationToken) ? ReadClient(reader) : null;
    }

    private static async Task<ProtocolClientRecord> ReadOneAsync(
        DbCommand command, CancellationToken cancellationToken)
    {
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("Protocol client insert/update returned no row.");
        return ReadClient(reader);
    }

    private static ProtocolClientRecord ReadClient(DbDataReader reader) =>
        new(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
            reader.GetString(3), reader.GetString(4), reader.GetBoolean(5),
            reader.IsDBNull(6) ? null : reader.GetFieldValue<DateTimeOffset>(6),
            reader.GetFieldValue<DateTimeOffset>(7),
            reader.IsDBNull(8) ? null : reader.GetFieldValue<DateTimeOffset>(8));

    private static void ValidateDisplayName(string value)
    {
        if (string.IsNullOrWhiteSpace(value) || !DisplayNamePattern.IsMatch(value))
            throw new ArgumentException("Protocol client name must be 3–48 letters, digits, dots, underscores or hyphens.");
    }

    private static void ValidateExpiry(DateTimeOffset? expiresAt)
    {
        if (expiresAt.HasValue &&
            (expiresAt.Value <= DateTimeOffset.UtcNow ||
             expiresAt.Value > DateTimeOffset.UtcNow.AddYears(2)))
            throw new ArgumentException("Client expiry must be in the future and within two years.");
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}

public sealed class ProtocolEngineReconciler(
    ProtocolEngineService service,
    ILogger<ProtocolEngineReconciler> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMinutes(1));
        do
        {
            try
            {
                await service.ReconcileAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception exception)
            {
                logger.LogWarning(exception, "Protocol engine configuration reconciliation failed; it will retry.");
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}

public sealed class ProtocolEngineExecutorUnavailableException()
    : Exception("Protocol engine executor is unavailable.") { }

public sealed class ProtocolEngineExecutorException(string message)
    : Exception(message) { }

public sealed class ProtocolClientCapacityException()
    : Exception("The shared protocol engine reached its active-client capacity.") { }

public sealed class ProtocolEngineServiceStoppedException()
    : Exception("The protocol engine service is stopped.");
