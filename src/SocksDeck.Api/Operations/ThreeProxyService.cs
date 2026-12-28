using System.Data.Common;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Operations;

public sealed record ThreeProxyUser(
    Guid ProxyUserId,
    string DisplayUsername,
    string ProxyUsername,
    bool IsEnabled,
    DateTimeOffset? ExpiresAt,
    DateTimeOffset CreatedAt,
    DateTimeOffset? LastRotatedAt);

public sealed record ThreeProxyCreateRequest(
    string Username,
    string Password,
    DateTimeOffset? ExpiresAt);

public sealed record ThreeProxyConfigCredential(string Username, string PasswordHash);

public sealed record ThreeProxyConfigApplyResult(
    bool Active,
    int SocksPort,
    int HttpPort,
    int ConfiguredUsers,
    string Service,
    bool? Changed);

internal sealed record ThreeProxyExecutorRequest(
    string Operation,
    string? Password = null,
    int? SocksPort = null,
    int? HttpPort = null,
    IReadOnlyList<ThreeProxyConfigCredential>? Users = null);

internal sealed record ThreeProxyExecutorResponse(
    bool Ok,
    string? Error,
    string? PasswordHash,
    ThreeProxyConfigApplyResult? Result);

/// <summary>
/// Talks only to the dedicated root-owned proxy configuration socket.
/// The API never writes /etc/socksdeck and never runs commands as root.
/// </summary>
public sealed class ThreeProxyExecutor(IConfiguration configuration)
{
    private const int MaximumRequestBytes = 512 * 1024;
    private const int MaximumResponseCharacters = 8192;
    private readonly string _socketPath =
        configuration["SocksDeck:Proxy:ExecutorSocket"] ??
        "/run/socksdeck-proxyctl.sock";

    public async Task<string> HashPasswordAsync(
        string password, CancellationToken cancellationToken = default)
    {
        var response = await SendAsync(
            new ThreeProxyExecutorRequest("hash-password", Password: password),
            cancellationToken);
        if (string.IsNullOrWhiteSpace(response.PasswordHash))
            throw new ThreeProxyExecutorException("The proxy password hasher returned no hash.");
        return response.PasswordHash;
    }

    public async Task<ThreeProxyConfigApplyResult> ApplyConfigAsync(
        IReadOnlyList<ThreeProxyConfigCredential> users,
        int socksPort, int httpPort,
        CancellationToken cancellationToken = default)
    {
        var response = await SendAsync(new ThreeProxyExecutorRequest(
            "apply-config", SocksPort: socksPort, HttpPort: httpPort, Users: users),
            cancellationToken);
        return response.Result ??
            throw new ThreeProxyExecutorException("The proxy executor omitted its configuration result.");
    }

    private async Task<ThreeProxyExecutorResponse> SendAsync(
        ThreeProxyExecutorRequest request, CancellationToken cancellationToken)
    {
        if (!OperatingSystem.IsLinux() || !File.Exists(_socketPath))
            throw new ThreeProxyExecutorUnavailableException();

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(30));
        try
        {
            var payload = JsonSerializer.SerializeToUtf8Bytes(
                request, new JsonSerializerOptions(JsonSerializerDefaults.Web)
                { DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull });
            if (payload.Length > MaximumRequestBytes)
                throw new ThreeProxyExecutorException("The proxy configuration request exceeds its size limit.");

            using var socket = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
            await socket.ConnectAsync(new UnixDomainSocketEndPoint(_socketPath), timeout.Token);
            await using var stream = new NetworkStream(socket, ownsSocket: false);
            await stream.WriteAsync(payload, timeout.Token);
            await stream.WriteAsync(new byte[] { (byte)'\n' }, timeout.Token);
            await stream.FlushAsync(timeout.Token);

            using var reader = new StreamReader(stream, Encoding.UTF8, leaveOpen: true);
            var line = await reader.ReadLineAsync(timeout.Token);
            if (string.IsNullOrWhiteSpace(line) || line.Length > MaximumResponseCharacters)
                throw new ThreeProxyExecutorException("The proxy executor returned an invalid response.");

            var response = JsonSerializer.Deserialize<ThreeProxyExecutorResponse>(
                line, new JsonSerializerOptions(JsonSerializerDefaults.Web)
                {
                    PropertyNameCaseInsensitive = true
                });
            if (response is null)
                throw new ThreeProxyExecutorException("The proxy executor returned an empty response.");
            if (!response.Ok)
                throw new ThreeProxyExecutorException(response.Error ?? "The proxy operation was rejected.");
            return response;
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new ThreeProxyExecutorException("The proxy executor timed out.");
        }
        catch (SocketException)
        {
            throw new ThreeProxyExecutorUnavailableException();
        }
        catch (IOException)
        {
            throw new ThreeProxyExecutorUnavailableException();
        }
        catch (JsonException)
        {
            throw new ThreeProxyExecutorException("The proxy executor returned malformed JSON.");
        }
    }
}

/// <summary>
/// Tenant-scoped proxy account lifecycle. Credential hashes are never returned
/// to the browser; the only global read is the narrowly scoped config snapshot
/// function used to rebuild the shared 3proxy process configuration.
/// </summary>
public sealed class ThreeProxyService
{
    private static readonly Regex UsernamePattern = new(
        "^[A-Za-z0-9][A-Za-z0-9_.-]{2,31}$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    public const int DefaultSocksPort = 1080;
    public const int DefaultHttpPort = 3128;
    public const string ServiceName = "socksdeck-3proxy.service";

    private readonly ThreeProxyExecutor _executor;
    private readonly ISocksDeckDbConnectionFactory _connections;

    /// <summary>Configured public SOCKS5 listener port for 3proxy.</summary>
    public int SocksPort { get; }

    /// <summary>Configured public HTTP CONNECT listener port for 3proxy.</summary>
    public int HttpPort { get; }

    public ThreeProxyService(
        ThreeProxyExecutor executor,
        ISocksDeckDbConnectionFactory connections,
        IConfiguration configuration)
    {
        _executor = executor;
        _connections = connections;
        SocksPort = ReadPort(configuration, "SocksDeck:Proxy:SocksPort", DefaultSocksPort);
        HttpPort = ReadPort(configuration, "SocksDeck:Proxy:HttpPort", DefaultHttpPort);
        if (SocksPort == HttpPort)
            throw new InvalidOperationException("The SOCKS5 and HTTP CONNECT proxy ports must differ.");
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

    public async Task<IReadOnlyList<ThreeProxyUser>> ListAsync(
        TenantDatabaseSession session, CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT proxy_user_id, display_username, proxy_username, is_enabled,
                   expires_at, created_at, last_rotated_at
              FROM public.socksdeck_proxy_users
             ORDER BY created_at DESC;
            """;
        var result = new List<ThreeProxyUser>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            result.Add(new ThreeProxyUser(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetBoolean(3),
                reader.IsDBNull(4) ? null : reader.GetFieldValue<DateTimeOffset>(4),
                reader.GetFieldValue<DateTimeOffset>(5),
                reader.IsDBNull(6) ? null : reader.GetFieldValue<DateTimeOffset>(6)));
        }
        return result;
    }

    public async Task<ThreeProxyUser> CreateAsync(
        TenantDatabaseSession session, ThreeProxyCreateRequest request,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(request.Username) ||
            !UsernamePattern.IsMatch(request.Username))
            throw new ArgumentException("Proxy username must be 3–32 letters, numbers, dots, underscores or hyphens.");
        if (string.IsNullOrEmpty(request.Password) ||
            request.Password.Length is < 16 or > 128 ||
            request.Password.Any(char.IsControl))
            throw new ArgumentException("Proxy password must contain 16–128 non-control characters.");
        if (request.ExpiresAt.HasValue &&
            (request.ExpiresAt.Value <= DateTimeOffset.UtcNow ||
             request.ExpiresAt.Value > DateTimeOffset.UtcNow.AddYears(2)))
            throw new ArgumentException("Proxy expiry must be in the future and within two years.");

        var proxyUsername = session.Membership.Slug + "." + request.Username;
        if (proxyUsername.Length > 96)
            throw new ArgumentException("The generated proxy username exceeds the supported length.");

        var passwordHash = await _executor.HashPasswordAsync(request.Password, cancellationToken);
        var userId = Guid.NewGuid();
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            INSERT INTO public.socksdeck_proxy_users (
                proxy_user_id, tenant_id, display_username, proxy_username,
                password_hash, is_enabled, expires_at
            ) VALUES (
                @proxy_user_id, @tenant_id, @display_username, @proxy_username,
                @password_hash, TRUE, @expires_at
            )
            RETURNING proxy_user_id, display_username, proxy_username, is_enabled,
                      expires_at, created_at, last_rotated_at;
            """;
        Add(command, "proxy_user_id", userId);
        Add(command, "tenant_id", session.Membership.TenantId);
        Add(command, "display_username", request.Username);
        Add(command, "proxy_username", proxyUsername);
        Add(command, "password_hash", passwordHash);
        Add(command, "expires_at", request.ExpiresAt.HasValue ? request.ExpiresAt.Value.ToUniversalTime() : DBNull.Value);
        var created = await ReadOneAsync(command, cancellationToken);
        return created;
    }

    public async Task SetEnabledAsync(
        TenantDatabaseSession session, Guid proxyUserId, bool enabled,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            UPDATE public.socksdeck_proxy_users
               SET is_enabled = @enabled, updated_at = now()
             WHERE proxy_user_id = @proxy_user_id
               AND ( @enabled = FALSE OR expires_at IS NULL OR expires_at > now());
            """;
        Add(command, "enabled", enabled);
        Add(command, "proxy_user_id", proxyUserId);
        if (await command.ExecuteNonQueryAsync(cancellationToken) != 1)
            throw new KeyNotFoundException("Proxy user not found or its expiry has passed.");
    }

    public async Task RotatePasswordAsync(
        TenantDatabaseSession session, Guid proxyUserId, string newPassword,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrEmpty(newPassword) || newPassword.Length is < 16 or > 128 ||
            newPassword.Any(char.IsControl))
            throw new ArgumentException("Proxy password must contain 16–128 non-control characters.");
        var passwordHash = await _executor.HashPasswordAsync(newPassword, cancellationToken);
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            UPDATE public.socksdeck_proxy_users
               SET password_hash = @password_hash,
                   updated_at = now(),
                   last_rotated_at = now()
             WHERE proxy_user_id = @proxy_user_id;
            """;
        Add(command, "password_hash", passwordHash);
        Add(command, "proxy_user_id", proxyUserId);
        if (await command.ExecuteNonQueryAsync(cancellationToken) != 1)
            throw new KeyNotFoundException("Proxy user not found.");
    }

    public async Task ReconcileAsync(CancellationToken cancellationToken = default)
    {
        await using var connection = await OpenConnectionAsync(cancellationToken);
        await ApplySnapshotAsync(connection, null, cancellationToken);
    }

    private async Task ApplySnapshotAsync(
        DbConnection connection, DbTransaction? transaction,
        CancellationToken cancellationToken)
    {
        await using var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = """
            SELECT proxy_username, password_hash
              FROM public.socksdeck_proxy_auth_snapshot();
            """;
        var users = new List<ThreeProxyConfigCredential>();
        await using (var reader = await command.ExecuteReaderAsync(cancellationToken))
        {
            while (await reader.ReadAsync(cancellationToken))
                users.Add(new ThreeProxyConfigCredential(reader.GetString(0), reader.GetString(1)));
        }
        await _executor.ApplyConfigAsync(users, SocksPort, HttpPort, cancellationToken);
    }

    private Task<DbConnection> OpenConnectionAsync(CancellationToken cancellationToken) =>
        _connections.OpenConnectionAsync(cancellationToken);

    private static async Task<ThreeProxyUser> ReadOneAsync(
        DbCommand command, CancellationToken cancellationToken)
    {
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("The proxy user insert returned no row.");
        return new ThreeProxyUser(
            reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
            reader.GetBoolean(3),
            reader.IsDBNull(4) ? null : reader.GetFieldValue<DateTimeOffset>(4),
            reader.GetFieldValue<DateTimeOffset>(5),
            reader.IsDBNull(6) ? null : reader.GetFieldValue<DateTimeOffset>(6));
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}

public sealed class ThreeProxyExecutorUnavailableException()
    : Exception("The restricted 3proxy executor is unavailable.") { }

public sealed class ThreeProxyExecutorException(string message)
    : Exception(message) { }
