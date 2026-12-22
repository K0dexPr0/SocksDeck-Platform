using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

internal static class PostgresPersistenceRegistrationTests
{
    public static void Run()
    {
        var emptyConfiguration = new ConfigurationBuilder().Build();
        var emptyServices = new ServiceCollection();
        emptyServices.AddSocksDeckPostgresPersistence(emptyConfiguration);
        using (var provider = emptyServices.BuildServiceProvider())
        {
            Check(!provider.GetRequiredService<PostgresPersistenceStatus>().Configured,
                "PostgreSQL persistence remains optional when no secret is configured");
            Check(provider.GetService<IServiceOperationApprovalStore>() is null,
                "Approval store is not registered without database configuration");
        }

        var insecureConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                [PostgresPersistenceServiceCollectionExtensions.ConnectionStringConfigurationKey] =
                    "Host=db.example.test;Database=socksdeck;Username=socksdeck_api;Password=secret;SSL Mode=Require;Trust Server Certificate=true"
            }).Build();
        var rejected = false;
        try
        {
            new ServiceCollection().AddSocksDeckPostgresPersistence(insecureConfiguration);
        }
        catch (InvalidOperationException)
        {
            rejected = true;
        }
        Check(rejected, "PostgreSQL provider rejects non-verified TLS configuration");

        var secureConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                [PostgresPersistenceServiceCollectionExtensions.ConnectionStringConfigurationKey] =
                    "Host=db.example.test;Database=socksdeck;Username=socksdeck_api;Password=integration-secret;SSL Mode=VerifyFull;Trust Server Certificate=false"
            }).Build();
        var secureServices = new ServiceCollection();
        secureServices.AddSocksDeckPostgresPersistence(secureConfiguration);
        using var secureProvider = secureServices.BuildServiceProvider();
        Check(secureProvider.GetRequiredService<PostgresPersistenceStatus>().Configured,
            "PostgreSQL provider registers when full TLS verification is configured");
        Check(secureProvider.GetRequiredService<IServiceOperationApprovalStore>() is PostgresServiceOperationApprovalStore,
            "PostgreSQL approval store is registered in API composition");
        Check(secureProvider.GetRequiredService<IServiceOperationAuditWriter>() is PostgresServiceOperationAuditWriter,
            "PostgreSQL audit writer is registered in API composition");
        Check(secureProvider.GetRequiredService<ISocksDeckDbConnectionFactory>() is NpgsqlSocksDeckConnectionFactory,
            "Npgsql connection factory is registered in API composition");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"PostgreSQL registration test failed: {description}.");
    }
}
