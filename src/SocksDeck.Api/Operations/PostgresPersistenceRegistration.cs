using Npgsql;
using SocksDeck.Api.Tenancy;
using SocksDeck.Api.Nodes;
using SocksDeck.Api.Security;
using Microsoft.AspNetCore.Identity;

namespace SocksDeck.Api.Operations;

/// <summary>Indicates whether durable PostgreSQL persistence is configured in this process.</summary>
public sealed record PostgresPersistenceStatus(bool Configured);

/// <summary>Opens short-lived connections from the process-wide, TLS-verified Npgsql data source.</summary>
public sealed class NpgsqlSocksDeckConnectionFactory(NpgsqlDataSource dataSource)
    : ISocksDeckDbConnectionFactory
{
    public async Task<System.Data.Common.DbConnection> OpenConnectionAsync(
        CancellationToken cancellationToken = default) =>
        await dataSource.OpenConnectionAsync(cancellationToken);
}

/// <summary>
/// Registers production PostgreSQL persistence only when a connection secret is supplied.
/// Production connections must use full certificate and hostname verification.
/// </summary>
public static class PostgresPersistenceServiceCollectionExtensions
{
    public const string ConnectionStringConfigurationKey = "SocksDeck:Database:ConnectionString";

    public static IServiceCollection AddSocksDeckPostgresPersistence(
        this IServiceCollection services, IConfiguration configuration)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(configuration);

        var connectionString = configuration[ConnectionStringConfigurationKey];
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            services.AddSingleton(new PostgresPersistenceStatus(false));
            return services;
        }

        var builder = new NpgsqlConnectionStringBuilder(connectionString);
        if (string.IsNullOrWhiteSpace(builder.Host) ||
            string.IsNullOrWhiteSpace(builder.Database) ||
            string.IsNullOrWhiteSpace(builder.Username) ||
            string.IsNullOrWhiteSpace(builder.Password))
            throw new InvalidOperationException(
                "SocksDeck PostgreSQL configuration requires Host, Database, Username and a secret Password.");

        // Npgsql 10 always validates certificates according to SslMode; the
        // TrustServerCertificate option is obsolete and has no effect.
        if (builder.SslMode != SslMode.VerifyFull)
            throw new InvalidOperationException(
                "SocksDeck PostgreSQL requires SSL Mode=VerifyFull for certificate and hostname verification.");

        builder.Pooling = true;
        builder.Timeout = 15;
        builder.CommandTimeout = 30;
        builder.KeepAlive = 30;

        var dataSource = NpgsqlDataSource.Create(builder.ConnectionString);
        services.AddSingleton(dataSource);
        services.AddSingleton<ISocksDeckDbConnectionFactory, NpgsqlSocksDeckConnectionFactory>();
        services.AddSingleton<IServiceOperationApprovalStore, PostgresServiceOperationApprovalStore>();
        services.AddSingleton<IServiceOperationAuditWriter, PostgresServiceOperationAuditWriter>();
        services.AddSingleton<TenantMembershipResolver>();
        services.AddSingleton<PostgresNodeInventoryStore>();
        services.AddSingleton<NodeLifecycleService>();
        services.AddSingleton<NodeEnrollmentTokenService>();
        services.AddSingleton<AgentHeartbeatService>();
        services.AddSingleton<AgentTelemetryService>();
        services.AddSingleton<AgentEnrollmentService>();
        services.AddOptions<PasswordHasherOptions>();
        services.AddSingleton<IPasswordHasher<LocalPasswordSubject>, PasswordHasher<LocalPasswordSubject>>();
        services.AddSingleton<LocalAuthenticationService>();
        services.AddSingleton<HostServiceManager>();
        services.AddSingleton<HostServiceAuditWriter>();
        services.AddSingleton<ThreeProxyExecutor>();
        services.AddSingleton<ThreeProxyService>();
        services.AddSingleton<DashboardUserService>();
        services.AddHostedService<ThreeProxyConfigReconciler>();
        services.AddSingleton<ProtocolEngineExecutor>();
        services.AddSingleton<ProtocolEngineService>();
        services.AddHostedService<ProtocolEngineReconciler>();
        services.AddSingleton(new PostgresPersistenceStatus(true));
        return services;
    }
}
