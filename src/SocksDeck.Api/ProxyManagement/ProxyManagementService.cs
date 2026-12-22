using System.Data.Common;
using System.Net;
using System.Net.Sockets;
using System.Text.RegularExpressions;
using SocksDeck.Api.HostManagement;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.ProxyManagement;

public sealed record ProxyInboundView(
    Guid InboundId, string Engine, string Protocol, string ListenAddress,
    int ListenPort, bool Enabled, DateTimeOffset CreatedAt);

public sealed record ProxyClientView(
    Guid ClientId, string Username, bool AllowSocks5, bool AllowHttpConnect,
    long? DailyQuotaMb, DateTimeOffset? ExpiresAt, bool Enabled,
    DateTimeOffset CreatedAt);

public sealed class ProxyManagementService(
    ThreeProxyPasswordHasher passwordHasher,
    HostdClient hostd)
{
    private static readonly Regex UsernamePattern = new(
        "^[A-Za-z0-9_.-]{3,64}$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    public async Task<ProxyInboundView> CreateInboundAsync(
        TenantDatabaseSession session, Guid tenantId, Guid actorIdentityId,
        string protocol, string listenAddress, int listenPort,
        CancellationToken cancellationToken = default)
    {
        if (protocol is not ("socks5" or "http_connect"))
            throw new ArgumentException("Protocol must be socks5 or http_connect.", nameof(protocol));
        if (listenPort is < 1024 or > 65535)
            throw new ArgumentException("Proxy listener port must be between 1024 and 65535.", nameof(listenPort));
        if (!IPAddress.TryParse(listenAddress, out var address) || IsInvalidAddress(address))
            throw new ArgumentException("Listen address must be a valid unicast IP address.", nameof(listenAddress));

        try
        {
            using var probe = new Socket(address.AddressFamily, SocketType.Stream, ProtocolType.Tcp)
            {
                ExclusiveAddressUse = true
            };
            probe.Bind(new IPEndPoint(address, listenPort));
        }
        catch (SocketException)
        {
            throw new ArgumentException("The selected listener port is already in use.", nameof(listenPort));
        }

        await using (var count = session.Connection.CreateCommand())
        {
            count.Transaction = session.Transaction;
            count.CommandText = "SELECT count(*) FROM socksdeck_proxy_inbounds WHERE tenant_id = @tenant_id;";
            Add(count, "tenant_id", tenantId);
            if (Convert.ToInt64(await count.ExecuteScalarAsync(cancellationToken)) >= 16)
                throw new ArgumentException("A maximum of 16 proxy listeners is supported per tenant.");
        }

        var inboundId = Guid.NewGuid();
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            INSERT INTO socksdeck_proxy_inbounds (
                inbound_id, tenant_id, engine, protocol, listen_address,
                listen_port, enabled, created_by_identity_id
            ) VALUES (
                @inbound_id, @tenant_id, '3proxy', @protocol, @listen_address,
                @listen_port, TRUE, @created_by_identity_id
            )
            RETURNING created_at;
            """;
        Add(command, "inbound_id", inboundId);
        Add(command, "tenant_id", tenantId);
        Add(command, "protocol", protocol);
        Add(command, "listen_address", address);
        Add(command, "listen_port", listenPort);
        Add(command, "created_by_identity_id", actorIdentityId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("Proxy inbound insert did not return its creation timestamp.");
        var createdAt = reader.GetFieldValue<DateTimeOffset>(0);
        return new ProxyInboundView(
            inboundId, "3proxy", protocol, address.ToString(), listenPort, true, createdAt);
    }

    public async Task<ProxyClientView> CreateClientAsync(
        TenantDatabaseSession session, Guid tenantId, Guid actorIdentityId,
        string username, string password, bool allowSocks5, bool allowHttpConnect,
        long? dailyQuotaMb, DateTimeOffset? expiresAt,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(username) || !UsernamePattern.IsMatch(username))
            throw new ArgumentException("Username must be 3–64 letters, digits, dots, underscores, or hyphens.", nameof(username));
        if (!allowSocks5 && !allowHttpConnect)
            throw new ArgumentException("Enable at least one proxy protocol.");
        if (dailyQuotaMb.HasValue && dailyQuotaMb.Value is < 1 or > 1000000)
            throw new ArgumentException("Daily quota must be between 1 and 1,000,000 MB.", nameof(dailyQuotaMb));
        if (expiresAt.HasValue && expiresAt.Value <= DateTimeOffset.UtcNow)
            throw new ArgumentException("Expiry must be in the future.", nameof(expiresAt));

        await using (var count = session.Connection.CreateCommand())
        {
            count.Transaction = session.Transaction;
            count.CommandText = "SELECT count(*) FROM socksdeck_proxy_clients WHERE tenant_id = @tenant_id;";
            Add(count, "tenant_id", tenantId);
            if (Convert.ToInt64(await count.ExecuteScalarAsync(cancellationToken)) >= 500)
                throw new ArgumentException("A maximum of 500 proxy clients is supported per tenant.");
        }

        var encodedPassword = await passwordHasher.HashAsync(password, cancellationToken);
        var clientId = Guid.NewGuid();

        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            INSERT INTO socksdeck_proxy_clients (
                client_id, tenant_id, username, engine_password_hash,
                allow_socks5, allow_http_connect, daily_quota_mb, expires_at,
                enabled, created_by_identity_id
            ) VALUES (
                @client_id, @tenant_id, @username, @engine_password_hash,
                @allow_socks5, @allow_http_connect, @daily_quota_mb, @expires_at,
                TRUE, @created_by_identity_id
            )
            RETURNING counter_index, created_at;
            """;
        Add(command, "client_id", clientId);
        Add(command, "tenant_id", tenantId);
        Add(command, "username", username);
        Add(command, "engine_password_hash", encodedPassword);
        Add(command, "allow_socks5", allowSocks5);
        Add(command, "allow_http_connect", allowHttpConnect);
        Add(command, "daily_quota_mb", dailyQuotaMb is null ? DBNull.Value : dailyQuotaMb.Value);
        Add(command, "expires_at", expiresAt is null ? DBNull.Value : expiresAt.Value);
        Add(command, "created_by_identity_id", actorIdentityId);

        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            throw new InvalidOperationException("Proxy client insert did not return its generated metadata.");

        var createdAt = reader.GetFieldValue<DateTimeOffset>(1);
        return new ProxyClientView(
            clientId, username, allowSocks5, allowHttpConnect, dailyQuotaMb,
            expiresAt, true, createdAt);
    }

    public async Task<IReadOnlyList<ProxyInboundView>> GetInboundsAsync(
        TenantDatabaseSession session, Guid tenantId,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT inbound_id, engine, protocol, host(listen_address),
                   listen_port, enabled, created_at
              FROM socksdeck_proxy_inbounds
             WHERE tenant_id = @tenant_id
             ORDER BY listen_port;
            """;
        Add(command, "tenant_id", tenantId);
        var items = new List<ProxyInboundView>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            items.Add(new ProxyInboundView(
                reader.GetGuid(0), reader.GetString(1), reader.GetString(2),
                reader.GetString(3), reader.GetInt32(4), reader.GetBoolean(5),
                reader.GetFieldValue<DateTimeOffset>(6)));
        }
        return items;
    }

    public async Task<IReadOnlyList<ProxyClientView>> GetClientsAsync(
        TenantDatabaseSession session, Guid tenantId,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT client_id, username, allow_socks5, allow_http_connect,
                   daily_quota_mb, expires_at, enabled, created_at
              FROM socksdeck_proxy_clients
             WHERE tenant_id = @tenant_id
             ORDER BY username;
            """;
        Add(command, "tenant_id", tenantId);
        var items = new List<ProxyClientView>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            items.Add(new ProxyClientView(
                reader.GetGuid(0), reader.GetString(1), reader.GetBoolean(2),
                reader.GetBoolean(3), reader.IsDBNull(4) ? null : reader.GetInt64(4),
                reader.IsDBNull(5) ? null : reader.GetFieldValue<DateTimeOffset>(5),
                reader.GetBoolean(6), reader.GetFieldValue<DateTimeOffset>(7)));
        }
        return items;
    }

    public async Task<bool> SetClientEnabledAsync(
        TenantDatabaseSession session, Guid tenantId, Guid clientId, bool enabled,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            UPDATE socksdeck_proxy_clients
               SET enabled = @enabled, updated_at = now()
             WHERE tenant_id = @tenant_id AND client_id = @client_id;
            """;
        Add(command, "enabled", enabled);
        Add(command, "tenant_id", tenantId);
        Add(command, "client_id", clientId);
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1;
    }

    public async Task<bool> SetInboundEnabledAsync(
        TenantDatabaseSession session, Guid tenantId, Guid inboundId, bool enabled,
        CancellationToken cancellationToken = default)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            UPDATE socksdeck_proxy_inbounds
               SET enabled = @enabled, updated_at = now()
             WHERE tenant_id = @tenant_id AND inbound_id = @inbound_id;
            """;
        Add(command, "enabled", enabled);
        Add(command, "tenant_id", tenantId);
        Add(command, "inbound_id", inboundId);
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1;
    }

    public async Task<HostServiceResponse> ReconcileAsync(
        TenantDatabaseSession session, Guid tenantId,
        CancellationToken cancellationToken = default)
    {
        var inboundViews = await GetInboundsAsync(session, tenantId, cancellationToken);
        var clientViews = await GetActiveClientsForConfigurationAsync(session, tenantId, cancellationToken);
        var listeners = inboundViews
            .Where(inbound => inbound.Enabled)
            .Select(inbound => new HostProxyListener(
                inbound.Protocol, inbound.ListenAddress, inbound.ListenPort))
            .ToArray();
        return await hostd.Apply3ProxyConfigAsync(listeners, clientViews, cancellationToken);
    }

    private static async Task<IReadOnlyList<HostProxyClient>> GetActiveClientsForConfigurationAsync(
        TenantDatabaseSession session, Guid tenantId, CancellationToken cancellationToken)
    {
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT username, engine_password_hash, allow_socks5, allow_http_connect,
                   counter_index, daily_quota_mb
              FROM socksdeck_proxy_clients
             WHERE tenant_id = @tenant_id
               AND enabled = TRUE
               AND (expires_at IS NULL OR expires_at > now())
             ORDER BY username;
            """;
        Add(command, "tenant_id", tenantId);
        var items = new List<HostProxyClient>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            items.Add(new HostProxyClient(
                reader.GetString(0), reader.GetString(1), reader.GetBoolean(2),
                reader.GetBoolean(3), reader.GetInt64(4),
                reader.IsDBNull(5) ? null : reader.GetInt64(5)));
        }
        return items;
    }

    private static bool IsInvalidAddress(IPAddress address)
    {
        if (address.IsIPv4MappedToIPv6 || address.IsIPv6Multicast)
            return true;
        var bytes = address.GetAddressBytes();
        return address.AddressFamily == AddressFamily.InterNetwork &&
            ((bytes[0] is >= 224 and <= 239) || bytes.All(value => value == 255));
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
