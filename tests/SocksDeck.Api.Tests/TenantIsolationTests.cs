using Npgsql;
using System.Security.Cryptography;
using SocksDeck.Api.Operations;
using SocksDeck.Api.Tenancy;
using SocksDeck.Api.Nodes;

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

        var nodeA1 = Guid.NewGuid();
        var nodeA2 = Guid.NewGuid();
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_nodes (node_id, tenant_id, node_name, platform, architecture)
            VALUES (@node_id, @tenant_id, 'edge-01', 'linux', 'x64');
            """, ("node_id", nodeA1), ("tenant_id", tenantA));
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_nodes (node_id, tenant_id, node_name, platform, architecture)
            VALUES (@node_id, @tenant_id, 'edge-02', 'windows', 'x64');
            """, ("node_id", nodeA2), ("tenant_id", tenantA));
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_node_enrollment_tokens
                (enrollment_id, tenant_id, node_name, token_hash, expires_at)
            VALUES (@enrollment_id, @tenant_id, 'edge-03', @token_hash, now() + interval '10 minutes');
            """, ("enrollment_id", Guid.NewGuid()), ("tenant_id", tenantA),
            ("token_hash", SHA256.HashData(Guid.NewGuid().ToByteArray())));

        var identityA = await ResolveIdentityAsync(connection, transaction, "https://id.example.test/", "user-alpha");
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
            VALUES (@tenant_id, @identity_id, 'owner', 'active');
            """, ("tenant_id", tenantA), ("identity_id", identityA));

        var viewerIdentity = await ResolveIdentityAsync(
            connection, transaction, "https://id.example.test/", "user-viewer");
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
            VALUES (@tenant_id, @identity_id, 'viewer', 'active');
            """, ("tenant_id", tenantA), ("identity_id", viewerIdentity));

        var suspendedIdentity = await ResolveIdentityAsync(
            connection, transaction, "https://id.example.test/", "user-suspended");
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
            VALUES (@tenant_id, @identity_id, 'viewer', 'suspended');
            """, ("tenant_id", tenantA), ("identity_id", suspendedIdentity));

        await SetTenantAsync(connection, transaction, tenantB);
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenants (tenant_id, slug, display_name)
            VALUES (@tenant_id, 'tenant-bravo', 'Tenant Bravo');
            """, ("tenant_id", tenantB));

        var nodeB = Guid.NewGuid();
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_nodes (node_id, tenant_id, node_name, platform, architecture)
            VALUES (@node_id, @tenant_id, 'edge-01', 'linux', 'arm64');
            """, ("node_id", nodeB), ("tenant_id", tenantB));
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_node_enrollment_tokens
                (enrollment_id, tenant_id, node_name, token_hash, expires_at)
            VALUES (@enrollment_id, @tenant_id, 'edge-02', @token_hash, now() + interval '10 minutes');
            """, ("enrollment_id", Guid.NewGuid()), ("tenant_id", tenantB),
            ("token_hash", SHA256.HashData(Guid.NewGuid().ToByteArray())));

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
        Check(visibleMemberships == 3, "RLS exposes only memberships in the active tenant, including suspended records for administrative review");

        var sameIdentity = await ResolveIdentityAsync(connection, transaction,
            "https://id.example.test/", "user-alpha");
        Check(sameIdentity == identityA, "OIDC issuer/subject pair resolves to a stable identity across tenants");

        await transaction.CommitAsync();

        await using var noContextConnection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var noContextTransaction = (NpgsqlTransaction)await noContextConnection.BeginTransactionAsync();
        await ExecuteAsync(noContextConnection, noContextTransaction, "SET LOCAL ROLE socksdeck_runtime;");
        var hiddenWithoutContext = await ScalarIntAsync(noContextConnection, noContextTransaction,
            "SELECT count(*) FROM socksdeck_tenants;");
        var hiddenNodesWithoutContext = await ScalarIntAsync(noContextConnection, noContextTransaction,
            "SELECT count(*) FROM socksdeck_nodes;");
        var hiddenTokensWithoutContext = await ScalarIntAsync(noContextConnection, noContextTransaction,
            "SELECT count(*) FROM socksdeck_node_enrollment_tokens;");
        Check(hiddenWithoutContext == 0, "RLS denies tenant visibility when no tenant context is set");
        Check(hiddenNodesWithoutContext == 0, "RLS denies node visibility when no tenant context is set");
        Check(hiddenTokensWithoutContext == 0, "RLS denies enrollment-token visibility when no tenant context is set");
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

        await using var crossNodeConnection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var crossNodeTransaction = (NpgsqlTransaction)await crossNodeConnection.BeginTransactionAsync();
        await ExecuteAsync(crossNodeConnection, crossNodeTransaction, "SET LOCAL ROLE socksdeck_runtime;");
        await SetTenantAsync(crossNodeConnection, crossNodeTransaction, tenantA);
        var crossTenantNodeWriteRejected = false;
        try
        {
            await ExecuteAsync(crossNodeConnection, crossNodeTransaction, """
                INSERT INTO socksdeck_nodes (node_id, tenant_id, node_name, platform, architecture)
                VALUES (@node_id, @tenant_id, 'unauthorized-edge', 'linux', 'x64');
                """, ("node_id", Guid.NewGuid()), ("tenant_id", tenantB));
        }
        catch (PostgresException exception) when (exception.SqlState == "42501")
        {
            crossTenantNodeWriteRejected = true;
        }
        finally
        {
            await crossNodeTransaction.RollbackAsync();
        }
        Check(crossTenantNodeWriteRejected, "node RLS rejects cross-tenant writes");

        var runtimeFactory = new RuntimeRoleConnectionFactory(factory);
        await using (var runtimeReadinessConnection = await runtimeFactory.OpenConnectionAsync())
        {
            Check(await PostgresSchemaReadiness.IsReadyAsync(runtimeReadinessConnection),
                "restricted runtime role can evaluate schema readiness without elevated privileges");
        }
        var resolver = new TenantMembershipResolver(runtimeFactory);
        await using (var restrictedConnection = await runtimeFactory.OpenConnectionAsync())
        {
            var directIdentityReadDenied = false;
            try
            {
                await using var restrictedCommand = restrictedConnection.CreateCommand();
                restrictedCommand.CommandText = "SELECT count(*) FROM socksdeck_external_identities;";
                await restrictedCommand.ExecuteScalarAsync();
            }
            catch (PostgresException exception) when (exception.SqlState == "42501")
            {
                directIdentityReadDenied = true;
            }
            Check(directIdentityReadDenied, "runtime role cannot directly read the global external identity table");
        }

        var membershipsA = await resolver.ListActiveAsync("https://id.example.test/", "user-alpha");
        Check(membershipsA.Count == 1 && membershipsA[0].TenantId == tenantA &&
            membershipsA[0].Role == "owner", "membership resolver returns only active memberships for the exact OIDC identity");

        var nodeStore = new PostgresNodeInventoryStore();
        var sessionA = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (sessionA)
        {
            Check(sessionA.Membership.TenantId == tenantA, "tenant session binds the authorized tenant");
            var nodesA = await nodeStore.ListAsync(sessionA);
            Check(nodesA.Count == 2 && nodesA.Select(item => item.NodeId).ToHashSet().SetEquals(new[] { nodeA1, nodeA2 }),
                "node inventory returns only nodes belonging to tenant A");
            Check(nodesA.All(item => item.Status == "pending"),
                "newly registered node records begin in pending state");
            var tenantATokens = await ScalarIntAsync(sessionA.Connection, sessionA.Transaction,
                "SELECT count(*) FROM socksdeck_node_enrollment_tokens;");
            Check(tenantATokens == 1, "enrollment-token hashes are visible only within tenant A context");
        }

        var sessionB = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-bravo", tenantB);
        await using (sessionB)
        {
            var nodesB = await nodeStore.ListAsync(sessionB);
            Check(nodesB.Count == 1 && nodesB[0].NodeId == nodeB && nodesB[0].Architecture == "arm64",
                "node inventory returns only nodes belonging to tenant B");
            var tenantBTokens = await ScalarIntAsync(sessionB.Connection, sessionB.Transaction,
                "SELECT count(*) FROM socksdeck_node_enrollment_tokens;");
            Check(tenantBTokens == 1, "enrollment-token hashes are isolated to tenant B context");
        }

        await using (var reusedConnection = await runtimeFactory.OpenConnectionAsync())
        await using (var reusedTransaction = await reusedConnection.BeginTransactionAsync())
        {
            await using var noLeakCommand = reusedConnection.CreateCommand();
            noLeakCommand.Transaction = reusedTransaction;
            noLeakCommand.CommandText = "SELECT count(*) FROM socksdeck_tenants;";
            Check(Convert.ToInt32(await noLeakCommand.ExecuteScalarAsync()) == 0,
                "disposing a tenant session rolls back its transaction-local context before connection reuse");
            await reusedTransaction.RollbackAsync();
        }

        var wrongTenantRejected = false;
        try
        {
            await using var invalidSession = await resolver.OpenTenantSessionAsync(
                "https://id.example.test/", "user-alpha", tenantB);
        }
        catch (UnauthorizedAccessException)
        {
            wrongTenantRejected = true;
        }
        Check(wrongTenantRejected, "a valid tenant ID cannot bypass the identity's membership check");

        var membershipsB = await resolver.ListActiveAsync("https://id.example.test/", "user-bravo");
        Check(membershipsB.Count == 1 && membershipsB[0].TenantId == tenantB,
            "another identity resolves only its own tenant membership");

        var emptyMemberships = await resolver.ListActiveAsync("https://id.example.test/", "unknown-subject");
        Check(emptyMemberships.Count == 0, "unknown external identities receive no tenant memberships");

        var suspendedMemberships = await resolver.ListActiveAsync("https://id.example.test/", "user-suspended");
        Check(suspendedMemberships.Count == 0, "suspended memberships are not returned by the resolver");

        await TenantContextMiddlewareTests.RunAsync(resolver, tenantA, tenantB, "user-viewer");

        Console.WriteLine("Tenant isolation integration tests passed (RLS reads/writes, membership resolution, validated tenant selection and transaction-scoped sessions).");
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
        System.Data.Common.DbConnection connection, System.Data.Common.DbTransaction transaction, string sql)
    {
        await using var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = sql;
        return Convert.ToInt32(await command.ExecuteScalarAsync());
    }

    private sealed class RuntimeRoleConnectionFactory(ISocksDeckDbConnectionFactory inner)
        : ISocksDeckDbConnectionFactory
    {
        public async Task<System.Data.Common.DbConnection> OpenConnectionAsync(
            CancellationToken cancellationToken = default)
        {
            var connection = await inner.OpenConnectionAsync(cancellationToken);
            try
            {
                await using var command = connection.CreateCommand();
                command.CommandText = "SET ROLE socksdeck_runtime;";
                await command.ExecuteNonQueryAsync(cancellationToken);
                return connection;
            }
            catch
            {
                await connection.DisposeAsync();
                throw;
            }
        }
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"Tenant isolation test failed: {description}.");
    }
}
