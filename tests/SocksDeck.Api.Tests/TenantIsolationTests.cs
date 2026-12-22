using Npgsql;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

internal static class TenantIsolationTests
{
    public static async Task RunAsync(ISocksDeckDbConnectionFactory factory)
    {
        await using var connection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var transaction = (NpgsqlTransaction)await connection.BeginTransactionAsync();

        await ExecuteAsync(connection, transaction, "SET LOCAL ROLE socksdeck_runtime;");
        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();

        await SetTenantAsync(connection, transaction, tenantA);
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenants (tenant_id, slug, display_name)
            VALUES (@tenant_id, 'tenant-alpha', 'Tenant Alpha');
            """, ("tenant_id", tenantA));

        var identityA = await ResolveIdentityAsync(connection, transaction, "https://id.example.test/", "user-alpha");
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
            VALUES (@tenant_id, @identity_id, 'owner', 'active');
            """, ("tenant_id", tenantA), ("identity_id", identityA));

        await SetTenantAsync(connection, transaction, tenantB);
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenants (tenant_id, slug, display_name)
            VALUES (@tenant_id, 'tenant-bravo', 'Tenant Bravo');
            """, ("tenant_id", tenantB));

        var identityB = await ResolveIdentityAsync(connection, transaction, "https://id.example.test/", "user-bravo");
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
            VALUES (@tenant_id, @identity_id, 'owner', 'active');
            """, ("tenant_id", tenantB), ("identity_id", identityB));

        await SetTenantAsync(connection, transaction, tenantA);
        var visibleTenants = await ScalarIntAsync(connection, transaction,
            "SELECT count(*) FROM socksdeck_tenants;");
        var visibleMemberships = await ScalarIntAsync(connection, transaction,
            "SELECT count(*) FROM socksdeck_tenant_memberships;");
        Check(visibleTenants == 1, "RLS exposes only the active tenant");
        Check(visibleMemberships == 1, "RLS exposes only memberships in the active tenant");

        var sameIdentity = await ResolveIdentityAsync(connection, transaction,
            "https://id.example.test/", "user-alpha");
        Check(sameIdentity == identityA, "OIDC issuer/subject pair resolves to a stable identity across tenants");

        await transaction.CommitAsync();

        await using var noContextConnection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var noContextTransaction = (NpgsqlTransaction)await noContextConnection.BeginTransactionAsync();
        await ExecuteAsync(noContextConnection, noContextTransaction, "SET LOCAL ROLE socksdeck_runtime;");
        var hiddenWithoutContext = await ScalarIntAsync(noContextConnection, noContextTransaction,
            "SELECT count(*) FROM socksdeck_tenants;");
        Check(hiddenWithoutContext == 0, "RLS denies tenant visibility when no tenant context is set");
        await noContextTransaction.RollbackAsync();

        await using var crossTenantConnection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var crossTenantTransaction = (NpgsqlTransaction)await crossTenantConnection.BeginTransactionAsync();
        await ExecuteAsync(crossTenantConnection, crossTenantTransaction, "SET LOCAL ROLE socksdeck_runtime;");
        await SetTenantAsync(crossTenantConnection, crossTenantTransaction, tenantA);
        var crossTenantWriteRejected = false;
        try
        {
            await ExecuteAsync(crossTenantConnection, crossTenantTransaction, """
                INSERT INTO socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
                VALUES (@tenant_id, @identity_id, 'viewer', 'active');
                """, ("tenant_id", tenantB), ("identity_id", identityB));
        }
        catch (PostgresException exception) when (exception.SqlState == "42501")
        {
            crossTenantWriteRejected = true;
        }
        finally
        {
            await crossTenantTransaction.RollbackAsync();
        }

        Check(crossTenantWriteRejected, "RLS rejects cross-tenant membership writes");
        Console.WriteLine("Tenant isolation integration tests passed (RLS reads/writes, missing context, stable external identity).");
    }

    private static async Task SetTenantAsync(NpgsqlConnection connection, NpgsqlTransaction transaction, Guid tenantId)
    {
        await using var command = new NpgsqlCommand(
            "SELECT set_config('socksdeck.tenant_id', @tenant_id, true);", connection, transaction);
        command.Parameters.AddWithValue("tenant_id", tenantId.ToString("D"));
        await command.ExecuteNonQueryAsync();
    }

    private static async Task<Guid> ResolveIdentityAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction, string issuer, string subject)
    {
        await using var command = new NpgsqlCommand(
            "SELECT socksdeck_resolve_external_identity(@issuer, @subject);", connection, transaction);
        command.Parameters.AddWithValue("issuer", issuer);
        command.Parameters.AddWithValue("subject", subject);
        return (Guid)(await command.ExecuteScalarAsync())!;
    }

    private static async Task ExecuteAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction, string sql,
        params (string Name, object Value)[] parameters)
    {
        await using var command = new NpgsqlCommand(sql, connection, transaction);
        foreach (var parameter in parameters)
            command.Parameters.AddWithValue(parameter.Name, parameter.Value);
        await command.ExecuteNonQueryAsync();
    }

    private static async Task<int> ScalarIntAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction, string sql)
    {
        await using var command = new NpgsqlCommand(sql, connection, transaction);
        return Convert.ToInt32(await command.ExecuteScalarAsync());
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"Tenant isolation test failed: {description}.");
    }
}
