using System.Security.Cryptography;
using System.Text;
using Npgsql;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

internal static class PostgresServiceOperationStoreTests
{
    public static async Task RunIfConfiguredAsync()
    {
        var connectionString = Environment.GetEnvironmentVariable("SOCKSDECK_TEST_POSTGRES");
        if (string.IsNullOrWhiteSpace(connectionString))
        {
            Console.WriteLine("SKIP: PostgreSQL integration tests (SOCKSDECK_TEST_POSTGRES is not configured).");
            return;
        }

        var factory = new TestConnectionFactory(connectionString);
        await ResetDatabaseAsync(factory);
        await using (var readinessConnection = await factory.OpenConnectionAsync())
        {
            Check(await PostgresSchemaReadiness.IsReadyAsync(readinessConnection),
                "PostgreSQL readiness confirms migrations and isolated resolver-role ownership");
        }

        var approvals = new PostgresServiceOperationApprovalStore(factory);
        var audit = new PostgresServiceOperationAuditWriter(factory);
        var now = DateTimeOffset.UtcNow;

        var approval = NewApproval(now);
        Check(await approvals.TryCreateAsync(approval), "PostgreSQL creates a valid approval");
        Check(!await approvals.TryCreateAsync(approval), "PostgreSQL rejects duplicate approval");
        Check(!await approvals.TryConsumeAsync(approval.ApprovalId, new string('B', 64), DateTimeOffset.UtcNow),
            "PostgreSQL rejects a mismatched approval binding");

        var concurrentApproval = NewApproval(DateTimeOffset.UtcNow);
        Check(await approvals.TryCreateAsync(concurrentApproval), "PostgreSQL creates concurrent-consumption fixture");
        var consumeAt = DateTimeOffset.UtcNow;
        var consumeResults = await Task.WhenAll(Enumerable.Range(0, 24).Select(_ =>
            approvals.TryConsumeAsync(concurrentApproval.ApprovalId, concurrentApproval.BindingSha256, consumeAt)));
        Check(consumeResults.Count(result => result) == 1,
            "PostgreSQL permits exactly one concurrent approval consumer");

        var expired = NewApproval(DateTimeOffset.UtcNow.AddMinutes(-20), TimeSpan.FromMinutes(5));
        Check(await approvals.TryCreateAsync(expired), "PostgreSQL stores an expired approval fixture");
        Check(!await approvals.TryConsumeAsync(expired.ApprovalId, expired.BindingSha256, DateTimeOffset.UtcNow),
            "PostgreSQL rejects expired approvals");

        var events = Enumerable.Range(0, 12).Select(index => NewAuditEvent(index)).ToArray();
        await Task.WhenAll(events.Select(item => audit.AppendAsync(item)));
        await VerifyAuditChainAsync(factory, events.Length);
        await TenantIsolationTests.RunAsync(factory);

        Console.WriteLine("PostgreSQL integration tests passed (operation approval/audit, tenant RLS, node inventory, enrollment token hashing, agent public-key enrollment and replay protection).");
    }

    private static async Task ResetDatabaseAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using (var reset = connection.CreateCommand())
        {
            reset.CommandText = """
                DROP TABLE IF EXISTS socksdeck_operation_audit CASCADE;
                DROP TABLE IF EXISTS socksdeck_operation_approvals CASCADE;
                """;
            await reset.ExecuteNonQueryAsync();
        }

        await using (var role = connection.CreateCommand())
        {
            role.CommandText = """
                DO 'BEGIN
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_runtime'') THEN
                        CREATE ROLE socksdeck_runtime NOLOGIN;
                    END IF;
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_api'') THEN
                        CREATE ROLE socksdeck_api LOGIN;
                    END IF;
                    GRANT socksdeck_runtime TO socksdeck_api;
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_identity_resolver'') THEN
                        CREATE ROLE socksdeck_identity_resolver NOLOGIN BYPASSRLS;
                    END IF;
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_agent_enroller'') THEN
                        CREATE ROLE socksdeck_agent_enroller NOLOGIN BYPASSRLS;
                    END IF;
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_agent_authenticator'') THEN
                        CREATE ROLE socksdeck_agent_authenticator NOLOGIN BYPASSRLS;
                    END IF;
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_agent_authenticator'') THEN
                        CREATE ROLE socksdeck_agent_authenticator NOLOGIN BYPASSRLS;
                    END IF;
                END';
                """;
            await role.ExecuteNonQueryAsync();
        }

        await using (var tenantReset = connection.CreateCommand())
        {
            tenantReset.CommandText = """
                DROP FUNCTION IF EXISTS socksdeck_record_agent_heartbeat(UUID, BYTEA);
                DROP FUNCTION IF EXISTS socksdeck_get_agent_identity(UUID);
                DROP TABLE IF EXISTS socksdeck_agent_request_nonces CASCADE;
                DROP TABLE IF EXISTS socksdeck_tenant_audit CASCADE;
                DROP TABLE IF EXISTS socksdeck_node_enrollment_tokens CASCADE;
                DROP TABLE IF EXISTS socksdeck_nodes CASCADE;
                DROP TABLE IF EXISTS socksdeck_tenant_memberships CASCADE;
                DROP TABLE IF EXISTS socksdeck_tenants CASCADE;
                DROP TABLE IF EXISTS socksdeck_external_identities CASCADE;
                DROP FUNCTION IF EXISTS socksdeck_enroll_agent_node(BYTEA, VARCHAR, VARCHAR, VARCHAR, VARCHAR, BYTEA, VARCHAR);
                DROP FUNCTION IF EXISTS socksdeck_list_active_memberships(VARCHAR, VARCHAR);
                DROP FUNCTION IF EXISTS socksdeck_resolve_external_identity(VARCHAR, VARCHAR);
                """;
            await tenantReset.ExecuteNonQueryAsync();
        }

        Check(!await PostgresSchemaReadiness.IsReadyAsync(connection),
            "PostgreSQL readiness fails closed before required migrations are installed");

        var migrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "001_stage_1d_operation_security.sql");
        if (!File.Exists(migrationPath))
            throw new FileNotFoundException("PostgreSQL migration file was not found.", migrationPath);
        await using var migration = connection.CreateCommand();
        migration.CommandText = await File.ReadAllTextAsync(migrationPath);
        Console.WriteLine("Applying PostgreSQL migration 001...");
        await migration.ExecuteNonQueryAsync();

        var tenantMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "003_stage_1e_tenant_identity_isolation.sql");
        if (!File.Exists(tenantMigrationPath))
            throw new FileNotFoundException("Tenant isolation migration file was not found.", tenantMigrationPath);
        await using var tenantMigration = connection.CreateCommand();
        tenantMigration.CommandText = await File.ReadAllTextAsync(tenantMigrationPath);
        Console.WriteLine("Applying PostgreSQL tenant migrations 003-004...");
        await tenantMigration.ExecuteNonQueryAsync();

        var membershipMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "004_stage_1g_membership_resolution.sql");
        if (!File.Exists(membershipMigrationPath))
            throw new FileNotFoundException("Tenant membership migration file was not found.", membershipMigrationPath);
        await using var membershipMigration = connection.CreateCommand();
        membershipMigration.CommandText = await File.ReadAllTextAsync(membershipMigrationPath);
        await membershipMigration.ExecuteNonQueryAsync();

        var nodeMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "005_stage_1i_node_registry.sql");
        if (!File.Exists(nodeMigrationPath))
            throw new FileNotFoundException("Node registry migration file was not found.", nodeMigrationPath);
        await using var nodeMigration = connection.CreateCommand();
        nodeMigration.CommandText = await File.ReadAllTextAsync(nodeMigrationPath);
        Console.WriteLine("Applying PostgreSQL migration 005...");
        await nodeMigration.ExecuteNonQueryAsync();

        var enrollmentAuditMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "006_stage_1j_enrollment_audit.sql");
        if (!File.Exists(enrollmentAuditMigrationPath))
            throw new FileNotFoundException("Enrollment audit migration file was not found.", enrollmentAuditMigrationPath);
        await using var enrollmentAuditMigration = connection.CreateCommand();
        enrollmentAuditMigration.CommandText = await File.ReadAllTextAsync(enrollmentAuditMigrationPath);
        Console.WriteLine("Applying PostgreSQL migration 006...");
        await enrollmentAuditMigration.ExecuteNonQueryAsync();

        var agentEnrollmentMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "007_stage_1k_agent_enrollment.sql");
        if (!File.Exists(agentEnrollmentMigrationPath))
            throw new FileNotFoundException("Agent enrollment migration file was not found.", agentEnrollmentMigrationPath);
        var agentEnrollmentSql = await File.ReadAllTextAsync(agentEnrollmentMigrationPath);
        var agentEnrollmentStatements = agentEnrollmentSql.Split(
            "-- socksdeck:statement", StringSplitOptions.RemoveEmptyEntries);
        var agentEnrollmentStatementNumber = 0;
        foreach (var statement in agentEnrollmentStatements)
        {
            var commandText = statement.Trim();
            if (string.IsNullOrWhiteSpace(commandText) || commandText.StartsWith("--", StringComparison.Ordinal))
                continue;

            agentEnrollmentStatementNumber++;
            Console.WriteLine($"Applying PostgreSQL migration 007 statement {agentEnrollmentStatementNumber}...");
            await using var agentEnrollmentCommand = connection.CreateCommand();
            agentEnrollmentCommand.CommandText = commandText;
            await agentEnrollmentCommand.ExecuteNonQueryAsync();
        }

        var agentHeartbeatMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "008_stage_1l_signed_agent_heartbeat.sql");
        if (!File.Exists(agentHeartbeatMigrationPath))
            throw new FileNotFoundException("Agent heartbeat migration file was not found.", agentHeartbeatMigrationPath);
        var agentHeartbeatSql = await File.ReadAllTextAsync(agentHeartbeatMigrationPath);
        var agentHeartbeatStatements = agentHeartbeatSql.Split(
            "-- socksdeck:statement", StringSplitOptions.RemoveEmptyEntries);
        var agentHeartbeatStatementNumber = 0;
        foreach (var statement in agentHeartbeatStatements)
        {
            var commandText = statement.Trim();
            if (string.IsNullOrWhiteSpace(commandText) || commandText.StartsWith("--", StringComparison.Ordinal))
                continue;

            agentHeartbeatStatementNumber++;
            Console.WriteLine($"Applying PostgreSQL migration 008 statement {agentHeartbeatStatementNumber}...");
            await using var agentHeartbeatCommand = connection.CreateCommand();
            agentHeartbeatCommand.CommandText = commandText;
            await agentHeartbeatCommand.ExecuteNonQueryAsync();
        }

        var agentHeartbeatMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "008_stage_1l_signed_agent_heartbeat.sql");
        if (!File.Exists(agentHeartbeatMigrationPath))
            throw new FileNotFoundException("Agent heartbeat migration file was not found.", agentHeartbeatMigrationPath);
        var agentHeartbeatSql = await File.ReadAllTextAsync(agentHeartbeatMigrationPath);
        var agentHeartbeatStatements = agentHeartbeatSql.Split(
            "-- socksdeck:statement", StringSplitOptions.RemoveEmptyEntries);
        var agentHeartbeatStatementNumber = 0;
        foreach (var statement in agentHeartbeatStatements)
        {
            var commandText = statement.Trim();
            if (string.IsNullOrWhiteSpace(commandText) || commandText.StartsWith("--", StringComparison.Ordinal))
                continue;

            agentHeartbeatStatementNumber++;
            Console.WriteLine($"Applying PostgreSQL migration 008 statement {agentHeartbeatStatementNumber}...");
            await using var agentHeartbeatCommand = connection.CreateCommand();
            agentHeartbeatCommand.CommandText = commandText;
            await agentHeartbeatCommand.ExecuteNonQueryAsync();
        }
    }

    private static ServiceOperationApproval NewApproval(DateTimeOffset createdAt, TimeSpan? lifetime = null)
    {
        var planId = Guid.NewGuid();
        return new ServiceOperationApproval(
            Guid.NewGuid(), planId, "socksdeck-api.service", ServiceOperation.Restart,
            new string('A', 64), new string('C', 64), "integration-test-actor",
            createdAt, createdAt.Add(lifetime ?? TimeSpan.FromMinutes(10)));
    }

    private static ServiceOperationAuditEvent NewAuditEvent(int index) =>
        new(Guid.NewGuid(), DateTimeOffset.UtcNow.AddMilliseconds(index), "integration-test-actor",
            "operation.test", Guid.NewGuid(), null, "socksdeck-api.service", ServiceOperation.Restart,
            new string('A', 64), new string('C', 64), "accepted", $"test-{index}");

    private static async Task VerifyAuditChainAsync(TestConnectionFactory factory, int expectedCount)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT previous_event_sha256, event_sha256, payload_json::text
              FROM socksdeck_operation_audit
             ORDER BY sequence_id;
            """;
        await using var reader = await command.ExecuteReaderAsync();
        var previous = new string('0', 64);
        var count = 0;
        while (await reader.ReadAsync())
        {
            var storedPrevious = reader.GetString(0);
            var storedHash = reader.GetString(1);
            var canonicalPayload = reader.GetString(2);
            var expectedHash = Convert.ToHexString(SHA256.HashData(
                Encoding.UTF8.GetBytes(previous + "\n" + canonicalPayload)));
            Check(storedPrevious == previous, $"Audit event {count + 1} links to its predecessor");
            Check(storedHash == expectedHash, $"Audit event {count + 1} hash matches canonical JSONB payload");
            previous = storedHash;
            count++;
        }
        Check(count == expectedCount, "PostgreSQL persists every concurrent audit event");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"PostgreSQL integration test failed: {description}.");
    }

    private sealed class TestConnectionFactory(string connectionString) : ISocksDeckDbConnectionFactory
    {
        public async Task<System.Data.Common.DbConnection> OpenConnectionAsync(CancellationToken cancellationToken = default)
        {
            var connection = new NpgsqlConnection(connectionString);
            try
            {
                await connection.OpenAsync(cancellationToken);
                return connection;
            }
            catch
            {
                await connection.DisposeAsync();
                throw;
            }
        }
    }
}
