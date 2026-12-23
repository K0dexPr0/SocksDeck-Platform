using System.Data.Common;
using System.Security.Cryptography;
using System.Text;
using Npgsql;
using Microsoft.AspNetCore.Identity;
using SocksDeck.Api.Operations;
using SocksDeck.Api.Security;

namespace SocksDeck.Api.Tests;

internal static class DbParameterCollectionExtensions
{
    internal static void AddParam(this DbParameterCollection parameters, string name, object value)
    {
        var param = new NpgsqlParameter(name, value);
        parameters.Add(param);
    }
}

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
        await VerifyAgentCommandSchemaAsync(factory);
        await VerifyUpdaterMigrationLedgerAsync(factory);
        await VerifyRuntimeRoleBoundaryAsync(factory);
        await VerifySecurityDefinerSearchPathsAsync(factory);
        await VerifyAgentCommandTenantIsolationAsync(factory);
        await using (var readinessConnection = await factory.OpenConnectionAsync())
        {
            Check(await PostgresSchemaReadiness.IsReadyAsync(readinessConnection),
                "PostgreSQL readiness confirms migrations and isolated resolver-role ownership");
        }
        await VerifyReadinessRejectsPrivilegedApiRoleAsync(factory);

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

        await VerifyLocalOwnerBootstrapAsync(factory);
        await VerifyLocalAuthenticationServiceAsync(factory);
        await VerifyHostServiceAuditAsync(factory);
        await VerifyProxyCredentialIsolationAsync(factory);
        await VerifyProtocolCredentialIsolationAsync(factory);

        Console.WriteLine("PostgreSQL integration tests passed (operation approval/audit, tenant RLS, API/runtime role isolation, SECURITY DEFINER search_path hardening, updater migration ledger isolation, node inventory, enrollment, telemetry and one-time local owner bootstrap).");
    }

    private static async Task ResetDatabaseAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using (var reset = connection.CreateCommand())
        {
            reset.CommandText = """
                DROP TABLE IF EXISTS public.socksdeck_updater_migrations CASCADE;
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
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_migrator'') THEN
                        CREATE ROLE socksdeck_migrator NOLOGIN;
                    END IF;
                    REVOKE CREATE ON SCHEMA public FROM PUBLIC;
                    GRANT USAGE, CREATE ON SCHEMA public TO socksdeck_migrator;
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
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_local_authenticator'') THEN
                        CREATE ROLE socksdeck_local_authenticator NOLOGIN BYPASSRLS;
                    END IF;
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_proxy_configurator'') THEN
                        CREATE ROLE socksdeck_proxy_configurator NOLOGIN BYPASSRLS;
                    END IF;
                    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = ''socksdeck_protocol_configurator'') THEN
                        CREATE ROLE socksdeck_protocol_configurator NOLOGIN BYPASSRLS;
                    END IF;
                END';
                """;
            await role.ExecuteNonQueryAsync();
        }

        await using (var roleAttributes = connection.CreateCommand())
        {
            roleAttributes.CommandText = """
                ALTER ROLE socksdeck_migrator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
                ALTER ROLE socksdeck_runtime NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
                ALTER ROLE socksdeck_api LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
                ALTER ROLE socksdeck_identity_resolver NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
                ALTER ROLE socksdeck_agent_enroller NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
                ALTER ROLE socksdeck_agent_authenticator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
                ALTER ROLE socksdeck_local_authenticator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
                ALTER ROLE socksdeck_proxy_configurator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
                ALTER ROLE socksdeck_protocol_configurator NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION BYPASSRLS;
                REVOKE socksdeck_identity_resolver, socksdeck_agent_enroller,
                       socksdeck_agent_authenticator, socksdeck_local_authenticator,
                       socksdeck_proxy_configurator, socksdeck_protocol_configurator
                  FROM socksdeck_api;
                GRANT socksdeck_identity_resolver, socksdeck_agent_enroller,
                      socksdeck_agent_authenticator, socksdeck_local_authenticator,
                      socksdeck_proxy_configurator, socksdeck_protocol_configurator
                  TO socksdeck_migrator;
                """;
            await roleAttributes.ExecuteNonQueryAsync();
        }

        await using (var tenantReset = connection.CreateCommand())
        {
            tenantReset.CommandText = """
                DROP FUNCTION IF EXISTS socksdeck_protocol_config_snapshot() CASCADE;
                DROP TABLE IF EXISTS socksdeck_protocol_clients CASCADE;
                DROP FUNCTION IF EXISTS socksdeck_proxy_auth_snapshot() CASCADE;
                DROP TABLE IF EXISTS socksdeck_proxy_users CASCADE;
                DROP FUNCTION IF EXISTS socksdeck_bootstrap_local_owner(UUID, UUID, VARCHAR, VARCHAR, VARCHAR, VARCHAR);
                DROP TABLE IF EXISTS socksdeck_host_service_audit CASCADE;
                DROP TABLE IF EXISTS socksdeck_local_auth_bootstrap CASCADE;
                DROP TABLE IF EXISTS socksdeck_local_accounts CASCADE;
                DROP FUNCTION IF EXISTS socksdeck_record_agent_telemetry(UUID, BYTEA, JSONB);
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

        var agentTelemetryMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "009_stage_1w_node_telemetry.sql");
        if (!File.Exists(agentTelemetryMigrationPath))
            throw new FileNotFoundException("Agent telemetry migration file was not found.", agentTelemetryMigrationPath);
        var agentTelemetrySql = await File.ReadAllTextAsync(agentTelemetryMigrationPath);
        var agentTelemetryStatements = agentTelemetrySql.Split(
            "-- socksdeck:statement", StringSplitOptions.RemoveEmptyEntries);
        var agentTelemetryStatementNumber = 0;
        foreach (var statement in agentTelemetryStatements)
        {
            var commandText = statement.Trim();
            if (string.IsNullOrWhiteSpace(commandText) || commandText.StartsWith("--", StringComparison.Ordinal))
                continue;

            agentTelemetryStatementNumber++;
            Console.WriteLine($"Applying PostgreSQL migration 009 statement {agentTelemetryStatementNumber}...");
            await using var agentTelemetryCommand = connection.CreateCommand();
            agentTelemetryCommand.CommandText = commandText;
            await agentTelemetryCommand.ExecuteNonQueryAsync();
        }

        var localAuthMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "010_stage_2a_local_auth_bootstrap.sql");
        if (!File.Exists(localAuthMigrationPath))
            throw new FileNotFoundException("Local authentication migration file was not found.", localAuthMigrationPath);
        await using var localAuthMigration = connection.CreateCommand();
        localAuthMigration.CommandText = await File.ReadAllTextAsync(localAuthMigrationPath);
        Console.WriteLine("Applying PostgreSQL migration 010 (local owner bootstrap)...");
        await localAuthMigration.ExecuteNonQueryAsync();

        var hostServiceAuditMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "011_stage_2b_host_service_management.sql");
        if (!File.Exists(hostServiceAuditMigrationPath))
            throw new FileNotFoundException("Host service audit migration file was not found.", hostServiceAuditMigrationPath);
        await using var hostServiceAuditMigration = connection.CreateCommand();
        hostServiceAuditMigration.CommandText = await File.ReadAllTextAsync(hostServiceAuditMigrationPath);
        Console.WriteLine("Applying PostgreSQL migration 011 (host service audit)...");
        await hostServiceAuditMigration.ExecuteNonQueryAsync();

        var proxyMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "012_stage_2c_3proxy_socks_http.sql");
        if (!File.Exists(proxyMigrationPath))
            throw new FileNotFoundException("3proxy migration file was not found.", proxyMigrationPath);
        await using var proxyMigration = connection.CreateCommand();
        proxyMigration.CommandText = await File.ReadAllTextAsync(proxyMigrationPath);
        Console.WriteLine("Applying PostgreSQL migration 012 (3proxy accounts)...");
        await proxyMigration.ExecuteNonQueryAsync();

        var protocolMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "013_stage_2d_protocol_clients.sql");
        if (!File.Exists(protocolMigrationPath))
            throw new FileNotFoundException("Protocol client migration file was not found.", protocolMigrationPath);
        await using var protocolMigration = connection.CreateCommand();
        protocolMigration.CommandText = await File.ReadAllTextAsync(protocolMigrationPath);
        Console.WriteLine("Applying PostgreSQL migration 013 (protocol clients)...");
        await protocolMigration.ExecuteNonQueryAsync();

        var agentCommandsMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "014_stage_2e_agent_commands.sql");
        if (!File.Exists(agentCommandsMigrationPath))
            throw new FileNotFoundException("Agent command migration file was not found.", agentCommandsMigrationPath);
        var agentCommandsSql = await File.ReadAllTextAsync(agentCommandsMigrationPath);
        var agentCommandsStatements = agentCommandsSql.Split(
            "-- socksdeck:statement", StringSplitOptions.RemoveEmptyEntries);
        var agentCommandsStatementNumber = 0;
        foreach (var statement in agentCommandsStatements)
        {
            var commandText = statement.Trim();
            if (string.IsNullOrWhiteSpace(commandText) || commandText.StartsWith("--", StringComparison.Ordinal))
                continue;

            agentCommandsStatementNumber++;
            Console.WriteLine($"Applying PostgreSQL migration 014 statement {agentCommandsStatementNumber}...");
            await using var agentCommandsCommand = connection.CreateCommand();
            agentCommandsCommand.CommandText = commandText;
            await agentCommandsCommand.ExecuteNonQueryAsync();
        }

        var securityDefinerMigrationPath = Path.Combine(Directory.GetCurrentDirectory(),
            "database", "migrations", "015_stage_2e_security_definer_search_path.sql");
        if (!File.Exists(securityDefinerMigrationPath))
            throw new FileNotFoundException("SECURITY DEFINER hardening migration file was not found.", securityDefinerMigrationPath);
        var securityDefinerSql = await File.ReadAllTextAsync(securityDefinerMigrationPath);
        var securityDefinerStatements = securityDefinerSql.Split(
            "-- socksdeck:statement", StringSplitOptions.RemoveEmptyEntries);
        var securityDefinerStatementNumber = 0;
        await using (var setMigratorRole = connection.CreateCommand())
        {
            setMigratorRole.CommandText = "SET ROLE socksdeck_migrator;";
            await setMigratorRole.ExecuteNonQueryAsync();
        }
        try
        {
            foreach (var statement in securityDefinerStatements)
            {
                var commandText = statement.Trim();
                if (string.IsNullOrWhiteSpace(commandText) || commandText.StartsWith("--", StringComparison.Ordinal))
                    continue;

                securityDefinerStatementNumber++;
                Console.WriteLine($"Applying PostgreSQL migration 015 as socksdeck_migrator, statement {securityDefinerStatementNumber}...");
                await using var securityDefinerCommand = connection.CreateCommand();
                securityDefinerCommand.CommandText = commandText;
                await securityDefinerCommand.ExecuteNonQueryAsync();
            }
        }
        finally
        {
            await using var resetMigratorRole = connection.CreateCommand();
            resetMigratorRole.CommandText = "RESET ROLE;";
            await resetMigratorRole.ExecuteNonQueryAsync();
        }
    }

    private static async Task VerifySecurityDefinerSearchPathsAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using (var inspect = connection.CreateCommand())
        {
            inspect.CommandText = """
                SELECT count(*),
                       count(*) FILTER (WHERE NOT EXISTS (
                           SELECT 1
                             FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS setting(value)
                            WHERE setting.value = 'search_path=pg_catalog, public, pg_temp'
                       ))
                  FROM pg_proc AS p
                  JOIN pg_namespace AS n ON n.oid = p.pronamespace
                 WHERE n.nspname = 'public' AND p.prosecdef
                """;
            await using var reader = await inspect.ExecuteReaderAsync();
            Check(await reader.ReadAsync() && reader.GetInt64(0) >= 1,
                "PostgreSQL contains the expected SECURITY DEFINER functions");
            Check(reader.GetInt64(1) == 0,
                "every public SECURITY DEFINER function pins pg_temp last in search_path");
        }

        try
        {
            await using (var create = connection.CreateCommand())
            {
                create.CommandText = """
                    CREATE FUNCTION public.socksdeck_test_unsafe_definer()
                    RETURNS integer LANGUAGE sql SECURITY DEFINER AS 'SELECT 1';
                    """;
                await create.ExecuteNonQueryAsync();
            }
            Check(!await PostgresSchemaReadiness.IsReadyAsync(connection),
                "PostgreSQL readiness rejects a SECURITY DEFINER function with an unsafe default search_path");
        }
        finally
        {
            await using var drop = connection.CreateCommand();
            drop.CommandText = "DROP FUNCTION IF EXISTS public.socksdeck_test_unsafe_definer();";
            await drop.ExecuteNonQueryAsync();
        }

        Check(await PostgresSchemaReadiness.IsReadyAsync(connection),
            "PostgreSQL readiness recovers after the unsafe test function is removed");
    }

    private static async Task VerifyAgentCommandTenantIsolationAsync(TestConnectionFactory factory)
    {
        var tenantA = Guid.NewGuid();
        var tenantB = Guid.NewGuid();
        var nodeA = Guid.NewGuid();
        var nodeB = Guid.NewGuid();
        var commandA = Guid.NewGuid();
        var commandB = Guid.NewGuid();

        await using (var seed = await factory.OpenConnectionAsync())
        {
            foreach (var tenant in new[] { tenantA, tenantB })
            {
                await using var insertTenant = seed.CreateCommand();
                insertTenant.CommandText = """
                    INSERT INTO public.socksdeck_tenants (tenant_id, slug, display_name, status)
                    VALUES (@tenant_id, @slug, @display_name, 'active');
                    """;
                insertTenant.Parameters.AddParam("tenant_id", tenant);
                insertTenant.Parameters.AddParam("slug", $"cmd-{tenant:N}"[..20]);
                insertTenant.Parameters.AddParam("display_name", $"Command tenant {tenant:N}"[..24]);
                await insertTenant.ExecuteNonQueryAsync();
            }

            foreach (var item in new[] { (Tenant: tenantA, Node: nodeA, Name: "node-a"), (Tenant: tenantB, Node: nodeB, Name: "node-b") })
            {
                await using var insertNode = seed.CreateCommand();
                insertNode.CommandText = """
                    INSERT INTO public.socksdeck_nodes
                        (node_id, tenant_id, node_name, platform, architecture, status)
                    VALUES (@node_id, @tenant_id, @node_name, 'linux', 'x64', 'online');
                    """;
                insertNode.Parameters.AddParam("node_id", item.Node);
                insertNode.Parameters.AddParam("tenant_id", item.Tenant);
                insertNode.Parameters.AddParam("node_name", $"{item.Name}-{item.Node:N}"[..40]);
                await insertNode.ExecuteNonQueryAsync();
            }

            foreach (var item in new[] { (Tenant: tenantA, Node: nodeA, Command: commandA), (Tenant: tenantB, Node: nodeB, Command: commandB) })
            {
                await using var insertCommand = seed.CreateCommand();
                insertCommand.CommandText = """
                    INSERT INTO public.socksdeck_agent_commands
                        (command_id, tenant_id, node_id, sequence_number, idempotency_key,
                         operation, arguments, payload_sha256, expires_at)
                    VALUES
                        (@command_id, @tenant_id, @node_id, 1, @idempotency_key,
                         'host.health.get', '{}'::jsonb, decode(repeat('11', 32), 'hex'),
                         clock_timestamp() + INTERVAL '5 minutes');
                    """;
                insertCommand.Parameters.AddParam("command_id", item.Command);
                insertCommand.Parameters.AddParam("tenant_id", item.Tenant);
                insertCommand.Parameters.AddParam("node_id", item.Node);
                insertCommand.Parameters.AddParam("idempotency_key", Guid.NewGuid());
                await insertCommand.ExecuteNonQueryAsync();
            }
        }

        await using var api = await factory.OpenConnectionAsync();
        await using (var setRole = api.CreateCommand())
        {
            setRole.CommandText = "SET ROLE socksdeck_api;";
            await setRole.ExecuteNonQueryAsync();
        }
        await using var transaction = await api.BeginTransactionAsync();
        await using (var setTenant = api.CreateCommand())
        {
            setTenant.Transaction = transaction;
            setTenant.CommandText = "SELECT set_config('socksdeck.tenant_id', @tenant_id, TRUE);";
            setTenant.Parameters.AddParam("tenant_id", tenantA.ToString("D"));
            await setTenant.ExecuteScalarAsync();
        }

        await using (var visible = api.CreateCommand())
        {
            visible.Transaction = transaction;
            visible.CommandText = "SELECT count(*) FROM public.socksdeck_agent_commands;";
            Check(Convert.ToInt64(await visible.ExecuteScalarAsync()) == 1,
                "agent command RLS exposes only the selected tenant's command history");
        }

        await using (var savepoint = api.CreateCommand())
        {
            savepoint.Transaction = transaction;
            savepoint.CommandText = "SAVEPOINT cross_tenant_command_insert;";
            await savepoint.ExecuteNonQueryAsync();
        }

        var crossTenantInsertRejected = false;
        try
        {
            await using var crossTenantInsert = api.CreateCommand();
            crossTenantInsert.Transaction = transaction;
            crossTenantInsert.CommandText = """
                INSERT INTO public.socksdeck_agent_commands
                    (command_id, tenant_id, node_id, sequence_number, idempotency_key,
                     operation, arguments, payload_sha256, expires_at)
                VALUES
                    (@command_id, @tenant_id, @node_id, 2, @idempotency_key,
                     'host.health.get', '{}'::jsonb, decode(repeat('22', 32), 'hex'),
                     clock_timestamp() + INTERVAL '5 minutes');
                """;
            crossTenantInsert.Parameters.AddParam("command_id", Guid.NewGuid());
            crossTenantInsert.Parameters.AddParam("tenant_id", tenantB);
            crossTenantInsert.Parameters.AddParam("node_id", nodeB);
            crossTenantInsert.Parameters.AddParam("idempotency_key", Guid.NewGuid());
            await crossTenantInsert.ExecuteNonQueryAsync();
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.InsufficientPrivilege)
        {
            crossTenantInsertRejected = true;
        }

        await using (var rollbackSavepoint = api.CreateCommand())
        {
            rollbackSavepoint.Transaction = transaction;
            rollbackSavepoint.CommandText = "ROLLBACK TO SAVEPOINT cross_tenant_command_insert;";
            await rollbackSavepoint.ExecuteNonQueryAsync();
        }
        Check(crossTenantInsertRejected,
            "agent command RLS rejects inserting a command for another tenant even with a valid foreign node");

        await using (var verifyVisible = api.CreateCommand())
        {
            verifyVisible.Transaction = transaction;
            verifyVisible.CommandText = "SELECT count(*) FROM public.socksdeck_agent_commands;";
            Check(Convert.ToInt64(await verifyVisible.ExecuteScalarAsync()) == 1,
                "a rejected cross-tenant command insert leaves the selected tenant's queue unchanged");
        }
        await transaction.RollbackAsync();
    }

    private static async Task VerifyReadinessRejectsPrivilegedApiRoleAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        try
        {
            await using (var elevate = connection.CreateCommand())
            {
                elevate.CommandText = "ALTER ROLE socksdeck_api BYPASSRLS;";
                await elevate.ExecuteNonQueryAsync();
            }
            Check(!await PostgresSchemaReadiness.IsReadyAsync(connection),
                "PostgreSQL readiness rejects an API login with BYPASSRLS");
        }
        finally
        {
            await using var restore = connection.CreateCommand();
            restore.CommandText = "ALTER ROLE socksdeck_api NOBYPASSRLS;";
            await restore.ExecuteNonQueryAsync();
        }

        try
        {
            await using (var grant = connection.CreateCommand())
            {
                grant.CommandText = "GRANT socksdeck_agent_authenticator TO socksdeck_api;";
                await grant.ExecuteNonQueryAsync();
            }
            Check(!await PostgresSchemaReadiness.IsReadyAsync(connection),
                "PostgreSQL readiness rejects API membership in the BYPASSRLS agent authenticator role");
        }
        finally
        {
            await using var revoke = connection.CreateCommand();
            revoke.CommandText = "REVOKE socksdeck_agent_authenticator FROM socksdeck_api;";
            await revoke.ExecuteNonQueryAsync();
        }

        Check(await PostgresSchemaReadiness.IsReadyAsync(connection),
            "PostgreSQL readiness recovers after privileged API role grants are removed");
    }

    private static async Task VerifyRuntimeRoleBoundaryAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT api.rolcanlogin AND NOT api.rolsuper AND NOT api.rolbypassrls AND NOT api.rolcreatedb AND NOT api.rolcreaterole AND NOT api.rolreplication,
                   NOT runtime.rolcanlogin AND NOT runtime.rolsuper AND NOT runtime.rolbypassrls AND NOT runtime.rolcreatedb AND NOT runtime.rolcreaterole AND NOT runtime.rolreplication,
                   EXISTS (
                       SELECT 1 FROM pg_roles
                        WHERE rolname = 'socksdeck_migrator'
                          AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
                          AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication
                   ),
                   NOT EXISTS (
                       SELECT 1 FROM pg_roles
                        WHERE rolname IN ('socksdeck_identity_resolver', 'socksdeck_agent_enroller',
                                          'socksdeck_agent_authenticator', 'socksdeck_local_authenticator',
                                          'socksdeck_proxy_configurator', 'socksdeck_protocol_configurator')
                          AND (NOT rolbypassrls OR rolcanlogin OR rolsuper OR rolcreatedb
                               OR rolcreaterole OR rolreplication)
                   ),
                   pg_has_role('socksdeck_api', 'socksdeck_runtime', 'MEMBER'),
                   NOT pg_has_role('socksdeck_api', 'socksdeck_migrator', 'MEMBER'),
                   NOT pg_has_role('socksdeck_api', 'socksdeck_identity_resolver', 'MEMBER'),
                   NOT pg_has_role('socksdeck_api', 'socksdeck_agent_enroller', 'MEMBER'),
                   NOT pg_has_role('socksdeck_api', 'socksdeck_agent_authenticator', 'MEMBER'),
                   NOT pg_has_role('socksdeck_api', 'socksdeck_local_authenticator', 'MEMBER'),
                   NOT pg_has_role('socksdeck_api', 'socksdeck_proxy_configurator', 'MEMBER'),
                   NOT pg_has_role('socksdeck_api', 'socksdeck_protocol_configurator', 'MEMBER'),
                   NOT EXISTS (
                       SELECT 1
                         FROM pg_roles AS r
                        WHERE r.rolname IN (
                            'pg_read_all_data', 'pg_write_all_data', 'pg_read_server_files',
                            'pg_write_server_files', 'pg_execute_server_program', 'pg_signal_backend',
                            'pg_monitor', 'pg_checkpoint', 'pg_create_subscription',
                            'pg_database_owner', 'pg_use_reserved_connections', 'pg_maintain'
                        )
                          AND pg_has_role('socksdeck_api', r.rolname, 'MEMBER')
                   ),
                   has_schema_privilege('socksdeck_migrator', 'public', 'CREATE'),
                   NOT EXISTS (
                       SELECT 1
                         FROM pg_roles AS r
                        WHERE r.rolname IN ('socksdeck_identity_resolver', 'socksdeck_agent_enroller',
                                            'socksdeck_agent_authenticator', 'socksdeck_local_authenticator',
                                            'socksdeck_proxy_configurator', 'socksdeck_protocol_configurator')
                          AND NOT pg_has_role('socksdeck_migrator', r.rolname, 'MEMBER')
                   ),
                   NOT EXISTS (
                       SELECT 1
                         FROM pg_namespace AS ns
                         CROSS JOIN LATERAL aclexplode(COALESCE(ns.nspacl, acldefault('n', ns.nspowner))) AS acl
                        WHERE ns.nspname = 'public'
                          AND acl.grantee = 0
                          AND acl.privilege_type = 'CREATE'
                   ),
                   NOT EXISTS (
                       SELECT 1
                         FROM pg_class AS c
                         JOIN pg_namespace AS n ON n.oid = c.relnamespace
                         JOIN pg_roles AS r ON r.oid = c.relowner
                        WHERE n.nspname = 'public'
                          AND r.rolname IN ('socksdeck_api', 'socksdeck_runtime')
                          AND c.relkind IN ('r', 'p', 'S', 'v', 'm', 'f')
                   )
              FROM pg_roles AS api
              CROSS JOIN pg_roles AS runtime
             WHERE api.rolname = 'socksdeck_api'
               AND runtime.rolname = 'socksdeck_runtime'
            """;
        await using var reader = await command.ExecuteReaderAsync();
        Check(await reader.ReadAsync(), "PostgreSQL defines dedicated API and runtime roles");
        for (var index = 0; index < 17; index++)
            Check(reader.GetBoolean(index), $"API/runtime role isolation boundary {index + 1}");
        Check(!await reader.ReadAsync(), "PostgreSQL has one API/runtime role pair");
    }

    private static async Task VerifyUpdaterMigrationLedgerAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using (var create = connection.CreateCommand())
        {
            create.CommandText = """
                CREATE TABLE IF NOT EXISTS public.socksdeck_updater_migrations (
                    version VARCHAR(3) PRIMARY KEY CHECK (version ~ '^[0-9]{3}' AND length(version) = 3),
                    applied_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
                );
                ALTER TABLE public.socksdeck_updater_migrations OWNER TO socksdeck_migrator;
                REVOKE ALL ON TABLE public.socksdeck_updater_migrations FROM PUBLIC, socksdeck_runtime, socksdeck_api, socksdeck_agent_authenticator;
                GRANT SELECT, INSERT ON TABLE public.socksdeck_updater_migrations TO socksdeck_migrator;
                """;
            await create.ExecuteNonQueryAsync();
        }

        await using var verify = connection.CreateCommand();
        verify.CommandText = """
            SELECT pg_get_userbyid(c.relowner) = 'socksdeck_migrator',
                   has_table_privilege('socksdeck_migrator', 'public.socksdeck_updater_migrations', 'SELECT'),
                   has_table_privilege('socksdeck_migrator', 'public.socksdeck_updater_migrations', 'INSERT'),
                   NOT has_table_privilege('socksdeck_runtime', 'public.socksdeck_updater_migrations', 'SELECT'),
                   NOT has_table_privilege('socksdeck_runtime', 'public.socksdeck_updater_migrations', 'INSERT'),
                   NOT has_table_privilege('socksdeck_runtime', 'public.socksdeck_updater_migrations', 'UPDATE'),
                   NOT has_table_privilege('socksdeck_runtime', 'public.socksdeck_updater_migrations', 'DELETE'),
                   NOT has_table_privilege('socksdeck_api', 'public.socksdeck_updater_migrations', 'SELECT'),
                   NOT has_table_privilege('socksdeck_api', 'public.socksdeck_updater_migrations', 'INSERT'),
                   NOT has_table_privilege('socksdeck_agent_authenticator', 'public.socksdeck_updater_migrations', 'SELECT'),
                   NOT has_table_privilege('socksdeck_agent_authenticator', 'public.socksdeck_updater_migrations', 'INSERT')
              FROM pg_class c
              JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname = 'public' AND c.relname = 'socksdeck_updater_migrations'
            """;
        await using var reader = await verify.ExecuteReaderAsync();
        Check(await reader.ReadAsync(), "PostgreSQL creates the updater migration ledger");
        for (var index = 0; index < 11; index++)
            Check(reader.GetBoolean(index), $"Updater migration ledger privilege boundary {index + 1}");
        Check(!await reader.ReadAsync(), "PostgreSQL has a single updater migration ledger");
    }

    private static async Task VerifyAgentCommandSchemaAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT c.relrowsecurity, c.relforcerowsecurity,
                   EXISTS (
                       SELECT 1 FROM pg_proc p
                       JOIN pg_namespace n ON n.oid = p.pronamespace
                       JOIN pg_roles r ON r.oid = p.proowner
                        WHERE n.nspname = 'public' AND p.proname = 'socksdeck_claim_agent_command'
                          AND p.prosecdef AND r.rolname = 'socksdeck_agent_authenticator' AND r.rolbypassrls),
                   EXISTS (
                       SELECT 1 FROM pg_proc p
                       JOIN pg_namespace n ON n.oid = p.pronamespace
                       JOIN pg_roles r ON r.oid = p.proowner
                        WHERE n.nspname = 'public' AND p.proname = 'socksdeck_record_agent_command_result'
                          AND p.prosecdef AND r.rolname = 'socksdeck_agent_authenticator' AND r.rolbypassrls),
                   has_table_privilege('socksdeck_runtime', 'public.socksdeck_agent_commands', 'SELECT'),
                   has_table_privilege('socksdeck_runtime', 'public.socksdeck_agent_commands', 'INSERT'),
                   NOT has_table_privilege('socksdeck_runtime', 'public.socksdeck_agent_commands', 'UPDATE'),
                   NOT has_table_privilege('socksdeck_runtime', 'public.socksdeck_agent_commands', 'DELETE'),
                   position('lease_expires_at > clock_timestamp()' in
                       pg_get_functiondef('public.socksdeck_claim_agent_command(uuid,bytea)'::regprocedure)) > 0
              FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname = 'public' AND c.relname = 'socksdeck_agent_commands';
            """;
        await using var reader = await command.ExecuteReaderAsync();
        Check(await reader.ReadAsync(), "Stage 2E agent command table exists after migration 014");
        Check(reader.GetBoolean(0), "agent command table has row-level security enabled");
        Check(reader.GetBoolean(1), "agent command table forces row-level security");
        Check(reader.GetBoolean(2), "command claim is SECURITY DEFINER and owned by the dedicated BYPASSRLS authenticator role");
        Check(reader.GetBoolean(3), "command result persistence is SECURITY DEFINER and owned by the dedicated BYPASSRLS authenticator role");
        Check(reader.GetBoolean(4), "runtime role has tenant-scoped SELECT access for command history");
        Check(reader.GetBoolean(5), "runtime role has tenant-scoped INSERT access for command enqueue");
        Check(reader.GetBoolean(6), "runtime role cannot directly update agent command rows");
        Check(reader.GetBoolean(7), "runtime role cannot directly delete agent command rows");
        Check(reader.GetBoolean(8), "command claim function enforces one active lease per node before dispatching a later sequence");
        await reader.DisposeAsync();

        command.Parameters.Clear();
        command.CommandText = """
            SELECT socksdeck_record_agent_command_result(
                @node_id, decode(repeat('00', 32), 'hex'), @command_id,
                decode(repeat('11', 32), 'hex'), NULL, 'ok', '{}'::jsonb);
            """;
        command.Parameters.AddParam("node_id", Guid.NewGuid());
        command.Parameters.AddParam("command_id", Guid.NewGuid());
        Check(!(bool)(await command.ExecuteScalarAsync() ?? true),
            "database rejects a null command result status before node lookup");

        command.Parameters.Clear();
        command.CommandText = """
            SELECT socksdeck_record_agent_command_result(
                @node_id, decode(repeat('00', 32), 'hex'), @command_id,
                decode(repeat('11', 32), 'hex'), 'failed', 'unsafe result code', '{}'::jsonb);
            """;
        command.Parameters.AddParam("node_id", Guid.NewGuid());
        command.Parameters.AddParam("command_id", Guid.NewGuid());
        Check(!(bool)(await command.ExecuteScalarAsync() ?? true),
            "database rejects result codes outside the bounded alphanumeric/underscore/hyphen contract");
        Console.WriteLine("PostgreSQL migration 014 schema, forced-RLS, privilege-boundary and result-validation checks passed.");
    }

    private static async Task VerifyLocalOwnerBootstrapAsync(TestConnectionFactory factory)
    {
        async Task<bool> AttemptBootstrapAsync()
        {
            await using var connection = await factory.OpenConnectionAsync();
            await using (var setRole = connection.CreateCommand())
            {
                setRole.CommandText = "SET ROLE socksdeck_api;";
                await setRole.ExecuteNonQueryAsync();
            }
            await using var command = connection.CreateCommand();
            var accountId = Guid.NewGuid();
            command.CommandText = """
                SELECT installation_id, account_id, issuer
                  FROM socksdeck_bootstrap_local_owner(
                    @account_id, @identity_id, @email, @password_hash, @tenant_slug, @tenant_name);
                """;
            command.Parameters.AddParam("account_id", accountId);
            command.Parameters.AddParam("identity_id", Guid.NewGuid());
            command.Parameters.AddParam("email", $"owner-{accountId:N}@example.test");
            command.Parameters.AddParam("password_hash", "test-only-encoded-password-hash");
            command.Parameters.AddParam("tenant_slug", $"owner-{accountId:N}"[..18]);
            command.Parameters.AddParam("tenant_name", "SocksDeck Local Test");
            try
            {
                await using var reader = await command.ExecuteReaderAsync();
                if (!await reader.ReadAsync()) return false;
                var issuer = reader.GetString(2);
                return issuer.StartsWith("urn:socksdeck:local:", StringComparison.Ordinal);
            }
            catch (PostgresException exception) when (
                exception.SqlState is PostgresErrorCodes.ObjectNotInPrerequisiteState or PostgresErrorCodes.UniqueViolation)
            {
                return false;
            }
        }

        var attempts = await Task.WhenAll(AttemptBootstrapAsync(), AttemptBootstrapAsync());
        Check(attempts.Count(success => success) == 1,
            "PostgreSQL permits exactly one concurrent first-owner bootstrap");

        await using var verify = await factory.OpenConnectionAsync();
        await using var verifyCommand = verify.CreateCommand();
        verifyCommand.CommandText = """
            SELECT b.installation_id, b.owner_account_id, b.initialized_at,
                   a.email_normalized, i.issuer, i.subject,
                   count(m.identity_id) FILTER (WHERE m.role = 'owner'),
                   a.security_stamp
              FROM socksdeck_local_auth_bootstrap b
              JOIN socksdeck_local_accounts a ON a.account_id = b.owner_account_id
              JOIN socksdeck_external_identities i ON i.identity_id = a.identity_id
              JOIN socksdeck_tenant_memberships m ON m.identity_id = a.identity_id
             WHERE b.singleton = TRUE
             GROUP BY b.installation_id, b.owner_account_id, b.initialized_at,
                      a.email_normalized, i.issuer, i.subject;
            """;
        await using var verifyReader = await verifyCommand.ExecuteReaderAsync();
        Check(await verifyReader.ReadAsync(), "local bootstrap persists a complete owner identity");
        Check(verifyReader.GetGuid(0) != Guid.Empty, "local installation has a stable identifier");
        Check(verifyReader.GetGuid(1) != Guid.Empty, "local bootstrap records the owner account");
        Check(!verifyReader.IsDBNull(2), "local bootstrap records its completion time");
        var ownerEmail = verifyReader.GetString(3);
        var ownerAccountId = verifyReader.GetGuid(1);
        Check(ownerEmail.EndsWith("@example.test", StringComparison.Ordinal),
            "local bootstrap stores normalized email identity");
        Check(verifyReader.GetString(4).StartsWith("urn:socksdeck:local:", StringComparison.Ordinal),
            "local identity issuer is stable and installation-scoped");
        Check(verifyReader.GetString(5) == verifyReader.GetGuid(1).ToString("D"),
            "local subject is bound to the created account identifier");
        Check(verifyReader.GetInt64(6) == 1, "the bootstrapped identity receives exactly one owner membership");
        var ownerSecurityStamp = verifyReader.GetGuid(7);

        await using var loginLookupConnection = await factory.OpenConnectionAsync();
        await using (var setApiRole = loginLookupConnection.CreateCommand())
        {
            setApiRole.CommandText = "SET ROLE socksdeck_api;";
            await setApiRole.ExecuteNonQueryAsync();
        }
        await using (var loginLookup = loginLookupConnection.CreateCommand())
        {
            loginLookup.CommandText = """
                SELECT account_id, password_hash, issuer, subject
                  FROM socksdeck_get_local_account_for_login(@email);
                """;
            loginLookup.Parameters.AddParam("email", ownerEmail);
            await using var loginReader = await loginLookup.ExecuteReaderAsync();
            Check(await loginReader.ReadAsync(), "API role can retrieve a local login record through the scoped function");
            Check(loginReader.GetGuid(0) == ownerAccountId, "login lookup returns the expected account");
            Check(!string.IsNullOrWhiteSpace(loginReader.GetString(1)), "login lookup returns only an encoded password hash");
            Check(loginReader.GetString(2).StartsWith("urn:socksdeck:local:", StringComparison.Ordinal),
                "login lookup returns the local issuer");
        }
        var directIdentityReadRejected = false;
        try
        {
            await using var directRead = loginLookupConnection.CreateCommand();
            directRead.CommandText = "SELECT count(*) FROM socksdeck_external_identities;";
            await directRead.ExecuteScalarAsync();
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.InsufficientPrivilege)
        {
            directIdentityReadRejected = true;
        }
        Check(directIdentityReadRejected,
            "API role cannot directly read the global external identity table");

        var directPasswordReadRejected = false;
        try
        {
            await using var directPasswordRead = loginLookupConnection.CreateCommand();
            directPasswordRead.CommandText = "SELECT password_hash FROM socksdeck_local_accounts LIMIT 1;";
            await directPasswordRead.ExecuteScalarAsync();
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.InsufficientPrivilege)
        {
            directPasswordReadRejected = true;
        }
        Check(directPasswordReadRejected,
            "API role cannot directly read local password hashes");

        await using var validateSession = loginLookupConnection.CreateCommand();
        validateSession.CommandText = """
            SELECT socksdeck_validate_local_session(
                @account_id, @issuer, @subject, @security_stamp);
            """;
        validateSession.Parameters.AddParam("account_id", ownerAccountId);
        validateSession.Parameters.AddParam("issuer", $"urn:socksdeck:local:{Guid.Empty}");
        validateSession.Parameters.AddParam("subject", ownerAccountId.ToString("D"));
        validateSession.Parameters.AddParam("security_stamp", ownerSecurityStamp);
        Check(await validateSession.ExecuteScalarAsync() is false,
            "session validation rejects an issuer from another installation");

        await using var validateRealSession = loginLookupConnection.CreateCommand();
        validateRealSession.CommandText = """
            SELECT socksdeck_validate_local_session(
                @account_id, @issuer, @subject, @security_stamp);
            """;
        validateRealSession.Parameters.AddParam("account_id", ownerAccountId);
        validateRealSession.Parameters.AddParam("issuer", $"urn:socksdeck:local:{(await ReadInstallationIdAsync(factory)):D}");
        validateRealSession.Parameters.AddParam("subject", ownerAccountId.ToString("D"));
        validateRealSession.Parameters.AddParam("security_stamp", ownerSecurityStamp);
        Check(await validateRealSession.ExecuteScalarAsync() is true,
            "session validation accepts the correct installation identity and security stamp");
    }

    private static async Task VerifyLocalAuthenticationServiceAsync(TestConnectionFactory factory)
    {
        Guid accountId;
        string email;
        const string password = "SocksDeck-Integration-Password-42";

        // The SQL bootstrap test creates the sole owner with a deliberately fake
        // hash. Replace it with a real Identity hash so the application service,
        // not only the SECURITY DEFINER functions, is exercised end-to-end.
        var passwordHasher = new PasswordHasher<LocalPasswordSubject>();
        await using (var seed = await factory.OpenConnectionAsync())
        {
            await using var lookup = seed.CreateCommand();
            lookup.CommandText = """
                SELECT account_id, email_normalized
                  FROM socksdeck_local_accounts
                 LIMIT 1;
                """;
            await using var reader = await lookup.ExecuteReaderAsync();
            Check(await reader.ReadAsync(), "local authentication service fixture exists");
            accountId = reader.GetGuid(0);
            email = reader.GetString(1);
            await reader.DisposeAsync();

            await using var update = seed.CreateCommand();
            update.CommandText = """
                UPDATE socksdeck_local_accounts
                   SET password_hash = @password_hash,
                       access_failed_count = 0,
                       lockout_end_at = NULL,
                       is_enabled = TRUE
                 WHERE account_id = @account_id;
                """;
            update.Parameters.AddParam("password_hash",
                passwordHasher.HashPassword(new LocalPasswordSubject(accountId), password));
            update.Parameters.AddParam("account_id", accountId);
            Check(await update.ExecuteNonQueryAsync() == 1,
                "integration fixture receives a real ASP.NET Identity password hash");
        }

        var service = new LocalAuthenticationService(
            new ApiRoleConnectionFactory(factory), passwordHasher);

        Check(!await service.IsBootstrapAvailableAsync(),
            "application service reports one-time owner bootstrap as completed");

        for (var attempt = 1; attempt <= 5; attempt++)
        {
            Check(await service.AuthenticateAsync(email, "Incorrect-Password-42") is null,
                $"incorrect password attempt {attempt} is rejected");
        }

        await using (var verifyLockout = await factory.OpenConnectionAsync())
        {
            await using var command = verifyLockout.CreateCommand();
            command.CommandText = """
                SELECT access_failed_count, lockout_end_at
                  FROM socksdeck_local_accounts
                 WHERE account_id = @account_id;
                """;
            command.Parameters.AddParam("account_id", accountId);
            await using var reader = await command.ExecuteReaderAsync();
            Check(await reader.ReadAsync(), "local account lockout state is readable to the fixture");
            Check(reader.GetInt32(0) == 5, "five failed logins are recorded");
            Check(!reader.IsDBNull(1), "fifth failed login applies a timed lockout");
        }

        Check(await service.AuthenticateAsync(email, password) is null,
            "correct password is rejected while account lockout is active");

        // Expire the lockout deterministically instead of sleeping in the test.
        await using (var clearLockout = await factory.OpenConnectionAsync())
        {
            await using var command = clearLockout.CreateCommand();
            command.CommandText = """
                UPDATE socksdeck_local_accounts
                   SET access_failed_count = 0, lockout_end_at = now() - interval '1 second'
                 WHERE account_id = @account_id;
                """;
            command.Parameters.AddParam("account_id", accountId);
            await command.ExecuteNonQueryAsync();
        }

        var identity = await service.AuthenticateAsync(email.ToUpperInvariant(), password);
        Check(identity is not null, "correct password authenticates after lockout expiry");
        var authenticatedIdentity = identity
            ?? throw new InvalidOperationException("Expected a valid local authenticated identity.");
        Check(authenticatedIdentity.AccountId == accountId,
            "authenticated identity is bound to the local account");
        Check(authenticatedIdentity.Subject == accountId.ToString("D"),
            "authenticated subject is the stable account identifier");
        Check(authenticatedIdentity.Issuer.StartsWith("urn:socksdeck:local:", StringComparison.Ordinal),
            "authenticated issuer is installation-scoped");
        Check(authenticatedIdentity.SecurityStamp != Guid.Empty,
            "authenticated identity carries a security stamp");

        await using (var verifySuccessfulLogin = await factory.OpenConnectionAsync())
        {
            await using var command = verifySuccessfulLogin.CreateCommand();
            command.CommandText = """
                SELECT access_failed_count, lockout_end_at, last_login_at
                  FROM socksdeck_local_accounts
                 WHERE account_id = @account_id;
                """;
            command.Parameters.AddParam("account_id", accountId);
            await using var reader = await command.ExecuteReaderAsync();
            Check(await reader.ReadAsync(), "authenticated local account remains persisted");
            Check(reader.GetInt32(0) == 0,
                "successful authentication resets the failed-attempt counter");
            Check(reader.IsDBNull(1),
                "successful authentication clears the expired lockout timestamp");
            Check(!reader.IsDBNull(2),
                "successful authentication records the last-login timestamp");
        }

        Check(await service.ValidateSessionAsync(authenticatedIdentity.Issuer,
                authenticatedIdentity.Subject, authenticatedIdentity.SecurityStamp.ToString("D")),
            "application service validates the current session security stamp");
        Check(!await service.ValidateSessionAsync("urn:socksdeck:other-installation",
                authenticatedIdentity.Subject, authenticatedIdentity.SecurityStamp.ToString("D")),
            "application service rejects an issuer from another installation");

        await service.RevokeAllSessionsAsync(accountId);
        Check(!await service.ValidateSessionAsync(authenticatedIdentity.Issuer,
                authenticatedIdentity.Subject, authenticatedIdentity.SecurityStamp.ToString("D")),
            "logout revokes every existing session by rotating the security stamp");

        var reauthenticated = await service.AuthenticateAsync(email, password);
        Check(reauthenticated is not null,
            "successful authentication remains possible after session revocation");
        var authenticatedAgain = reauthenticated
            ?? throw new InvalidOperationException("Expected reauthentication after session revocation.");
        Check(authenticatedAgain.SecurityStamp != authenticatedIdentity.SecurityStamp,
            "new login receives the rotated security stamp");

        await using (var disable = await factory.OpenConnectionAsync())
        {
            await using var command = disable.CreateCommand();
            command.CommandText = """
                UPDATE socksdeck_local_accounts
                   SET is_enabled = FALSE
                 WHERE account_id = @account_id;
                """;
            command.Parameters.AddParam("account_id", accountId);
            await command.ExecuteNonQueryAsync();
        }

        Check(await service.AuthenticateAsync(email, password) is null,
            "disabled local accounts cannot authenticate");
        Check(!await service.ValidateSessionAsync(authenticatedAgain.Issuer,
                authenticatedAgain.Subject, authenticatedAgain.SecurityStamp.ToString("D")),
            "disabled local accounts cannot retain valid sessions");
    }

    private static async Task VerifyHostServiceAuditAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using (var setApiRole = connection.CreateCommand())
        {
            setApiRole.CommandText = "SET ROLE socksdeck_api;";
            await setApiRole.ExecuteNonQueryAsync();
        }

        var eventId = Guid.NewGuid();
        await using (var insert = connection.CreateCommand())
        {
            insert.CommandText = """
                INSERT INTO socksdeck_host_service_audit (
                    event_id, occurred_at, actor_issuer, actor_subject,
                    operation, service_name, reason, outcome, detail_code
                ) VALUES (
                    @event_id, now(), 'urn:socksdeck:test', 'test-owner',
                    'restart', 'nginx.service', 'CI audit test', 'requested', NULL
                );
                """;
            insert.Parameters.AddParam("event_id", eventId);
            await insert.ExecuteNonQueryAsync();
        }

        await using (var read = connection.CreateCommand())
        {
            read.CommandText = "SELECT count(*) FROM socksdeck_host_service_audit WHERE event_id = @event_id;";
            read.Parameters.AddParam("event_id", eventId);
            Check(Convert.ToInt64(await read.ExecuteScalarAsync()) == 1,
                "API role can read append-only host service audit events");
        }

        var updateRejected = false;
        try
        {
            await using var update = connection.CreateCommand();
            update.CommandText = "UPDATE socksdeck_host_service_audit SET outcome = 'succeeded' WHERE event_id = @event_id;";
            update.Parameters.AddParam("event_id", eventId);
            await update.ExecuteNonQueryAsync();
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.InsufficientPrivilege)
        {
            updateRejected = true;
        }
        Check(updateRejected, "API role cannot alter append-only host service audit events");
    }

    private static async Task VerifyProxyCredentialIsolationAsync(TestConnectionFactory factory)
    {
        Guid tenantOne;
        await using (var seed = await factory.OpenConnectionAsync())
        {
            await using (var tenantLookup = seed.CreateCommand())
            {
                tenantLookup.CommandText = "SELECT tenant_id FROM socksdeck_local_accounts LIMIT 1;";
                tenantOne = (Guid)(await tenantLookup.ExecuteScalarAsync()
                    ?? throw new InvalidOperationException("Local owner tenant fixture is missing."));
            }

            var tenantTwo = Guid.NewGuid();
            await using (var insertTenant = seed.CreateCommand())
            {
                insertTenant.CommandText = """
                    INSERT INTO socksdeck_tenants (tenant_id, slug, display_name, status)
                    VALUES (@tenant_id, @slug, 'Proxy tenant two', 'active');
                    """;
                insertTenant.Parameters.AddParam("tenant_id", tenantTwo);
                insertTenant.Parameters.AddParam("slug", $"proxy-{tenantTwo:N}"[..20]);
                await insertTenant.ExecuteNonQueryAsync();
            }

            async Task InsertProxyUserAsync(Guid tenantId, string display, string proxyName,
                string hash, bool enabled, DateTimeOffset? expiry = null, DateTimeOffset? created = null)
            {
                var proxyUserId = Guid.NewGuid();
                await using var insert = seed.CreateCommand();
                insert.CommandText = """
                    INSERT INTO socksdeck_proxy_users (
                        proxy_user_id, tenant_id, display_username, proxy_username,
                        password_hash, is_enabled, expires_at, created_at
                    ) VALUES (
                        @id, @tenant, @display, @proxy, @hash, @enabled, @expires, @created
                    );
                    """;
                insert.Parameters.AddParam("id", proxyUserId);
                insert.Parameters.AddParam("tenant", tenantId);
                insert.Parameters.AddParam("display", display);
                insert.Parameters.AddParam("proxy", proxyName);
                insert.Parameters.AddParam("hash", hash);
                insert.Parameters.AddParam("enabled", enabled);
                insert.Parameters.AddParam("expires", expiry.HasValue ? expiry.Value : DBNull.Value);
                insert.Parameters.AddParam("created", created ?? DateTimeOffset.UtcNow);
                await insert.ExecuteNonQueryAsync();
            }

            const string hashOne = "CR:$3$0123456789abcdef0123456789abcdef$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
            const string hashTwo = "CR:$3$abcdef0123456789abcdef0123456789$BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";
            await InsertProxyUserAsync(tenantOne, "client01", "owner.client01", hashOne, true);
            await InsertProxyUserAsync(tenantTwo, "client01", "tenanttwo.client01", hashTwo, true);
            await InsertProxyUserAsync(tenantTwo, "disabled01", "tenanttwo.disabled01", hashTwo, false);
            await InsertProxyUserAsync(tenantTwo, "expired01", "tenanttwo.expired01", hashTwo, true,
                DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(-2));
        }

        await using (var tenantConnection = await factory.OpenConnectionAsync())
        {
            await using (var setRole = tenantConnection.CreateCommand())
            {
                setRole.CommandText = "SET ROLE socksdeck_api;";
                await setRole.ExecuteNonQueryAsync();
            }
            await using var transaction = await tenantConnection.BeginTransactionAsync();
            await using (var setTenant = tenantConnection.CreateCommand())
            {
                setTenant.Transaction = transaction;
                setTenant.CommandText = "SELECT set_config('socksdeck.tenant_id', @tenant, TRUE);";
                setTenant.Parameters.AddParam("tenant", tenantOne.ToString("D"));
                await setTenant.ExecuteScalarAsync();
            }
            await using var count = tenantConnection.CreateCommand();
            count.Transaction = transaction;
            count.CommandText = "SELECT count(display_username) FROM socksdeck_proxy_users;";
            Check(Convert.ToInt64(await count.ExecuteScalarAsync()) == 1,
                "proxy user RLS limits tenant queries to the selected organization");
            await transaction.RollbackAsync();
        }

        await using (var apiConnection = await factory.OpenConnectionAsync())
        {
            await using (var setRole = apiConnection.CreateCommand())
            {
                setRole.CommandText = "SET ROLE socksdeck_api;";
                await setRole.ExecuteNonQueryAsync();
            }

            var directHashReadRejected = false;
            try
            {
                await using var directRead = apiConnection.CreateCommand();
                directRead.CommandText = "SELECT password_hash FROM socksdeck_proxy_users LIMIT 1;";
                await directRead.ExecuteScalarAsync();
            }
            catch (PostgresException exception) when (
                exception.SqlState == PostgresErrorCodes.InsufficientPrivilege)
            {
                directHashReadRejected = true;
            }
            Check(directHashReadRejected,
                "API runtime cannot directly read tenant proxy password hashes");

            await using var snapshot = apiConnection.CreateCommand();
            snapshot.CommandText = """
                SELECT count(*), count(*) FILTER (
                    WHERE proxy_username IN ('owner.client01', 'tenanttwo.client01'))
                  FROM socksdeck_proxy_auth_snapshot();
                """;
            await using var reader = await snapshot.ExecuteReaderAsync();
            Check(await reader.ReadAsync(), "proxy auth snapshot returns a result row");
            Check(reader.GetInt64(0) == 2,
                "proxy config snapshot excludes disabled and expired users");
            Check(reader.GetInt64(1) == 2,
                "proxy config snapshot exposes only enabled users across tenants");
        }
    }

    private static async Task VerifyProtocolCredentialIsolationAsync(TestConnectionFactory factory)
    {
        Guid tenantOne;
        Guid tenantOneClientId;
        await using (var seed = await factory.OpenConnectionAsync())
        {
            await using var tenantLookup = seed.CreateCommand();
            tenantLookup.CommandText = "SELECT tenant_id FROM socksdeck_local_accounts LIMIT 1;";
            tenantOne = (Guid)(await tenantLookup.ExecuteScalarAsync()
                ?? throw new InvalidOperationException("Local owner tenant fixture is missing."));

            var tenantTwo = Guid.NewGuid();
            await using var insertTenant = seed.CreateCommand();
            insertTenant.CommandText = """
                INSERT INTO socksdeck_tenants (tenant_id, slug, display_name, status)
                VALUES (@tenant_id, @slug, 'Protocol tenant two', 'active');
                """;
            insertTenant.Parameters.AddParam("tenant_id", tenantTwo);
            insertTenant.Parameters.AddParam("slug", $"protocol-{tenantTwo:N}"[..20]);
            await insertTenant.ExecuteNonQueryAsync();

            async Task<Guid> InsertClientAsync(Guid tenantId, string engine, string protocol,
                string display, string name, string secret, bool enabled,
                DateTimeOffset? expiry = null, DateTimeOffset? created = null)
            {
                var clientId = Guid.NewGuid();
                await using var insert = seed.CreateCommand();
                insert.CommandText = """
                    INSERT INTO socksdeck_protocol_clients (
                        protocol_client_id, tenant_id, engine, protocol, display_name,
                        client_name, credential_protected, is_enabled, expires_at, created_at
                    ) VALUES (
                        @id, @tenant, @engine, @protocol, @display,
                        @name, @secret, @enabled, @expires, @created
                    );
                    """;
                insert.Parameters.AddParam("id", clientId);
                insert.Parameters.AddParam("tenant", tenantId);
                insert.Parameters.AddParam("engine", engine);
                insert.Parameters.AddParam("protocol", protocol);
                insert.Parameters.AddParam("display", display);
                insert.Parameters.AddParam("name", name);
                insert.Parameters.AddParam("secret", secret);
                insert.Parameters.AddParam("enabled", enabled);
                insert.Parameters.AddParam("expires", expiry.HasValue ? expiry.Value : DBNull.Value);
                insert.Parameters.AddParam("created", created ?? DateTimeOffset.UtcNow);
                await insert.ExecuteNonQueryAsync();
                return clientId;
            }

            tenantOneClientId = await InsertClientAsync(tenantOne, "xray", "vless-reality",
                "client01", "owner.client01", "protected:vless-secret", true);
            await InsertClientAsync(tenantTwo, "sing-box", "shadowsocks-2022",
                "client01", "tenanttwo.client01", "protected:ss-secret", true);
            await InsertClientAsync(tenantTwo, "xray", "vless-reality",
                "disabled01", "tenanttwo.disabled01", "protected:disabled", false);
            await InsertClientAsync(tenantTwo, "sing-box", "shadowsocks-2022",
                "expired01", "tenanttwo.expired01", "protected:expired", true,
                DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(-2));
        }

        await using (var tenantConnection = await factory.OpenConnectionAsync())
        {
            await using (var setRole = tenantConnection.CreateCommand())
            {
                setRole.CommandText = "SET ROLE socksdeck_api;";
                await setRole.ExecuteNonQueryAsync();
            }
            await using var transaction = await tenantConnection.BeginTransactionAsync();
            await using (var setTenant = tenantConnection.CreateCommand())
            {
                setTenant.Transaction = transaction;
                setTenant.CommandText = "SELECT set_config('socksdeck.tenant_id', @tenant, TRUE);";
                setTenant.Parameters.AddParam("tenant", tenantOne.ToString("D"));
                await setTenant.ExecuteScalarAsync();
            }
            await using var count = tenantConnection.CreateCommand();
            count.Transaction = transaction;
            count.CommandText = "SELECT count(display_name) FROM socksdeck_protocol_clients;";
            Check(Convert.ToInt64(await count.ExecuteScalarAsync()) == 1,
                "protocol client RLS limits metadata to the selected tenant");
            await using (var scopedCredential = tenantConnection.CreateCommand())
            {
                scopedCredential.Transaction = transaction;
                scopedCredential.CommandText = """
                    SELECT credential_protected
                      FROM socksdeck_get_protocol_client_credential(@client_id);
                    """;
                scopedCredential.Parameters.AddParam("client_id", tenantOneClientId);
                var protectedValue = await scopedCredential.ExecuteScalarAsync();
                Check(protectedValue is string value && value == "protected:vless-secret",
                    "tenant-scoped SECURITY DEFINER lookup returns only its own encrypted credential");
            }
            await transaction.RollbackAsync();
        }

        await using var apiConnection = await factory.OpenConnectionAsync();
        await using (var setRole = apiConnection.CreateCommand())
        {
            setRole.CommandText = "SET ROLE socksdeck_api;";
            await setRole.ExecuteNonQueryAsync();
        }
        var directSecretReadRejected = false;
        try
        {
            await using var directRead = apiConnection.CreateCommand();
            directRead.CommandText = "SELECT credential_protected FROM socksdeck_protocol_clients LIMIT 1;";
            await directRead.ExecuteScalarAsync();
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.InsufficientPrivilege)
        {
            directSecretReadRejected = true;
        }
        Check(directSecretReadRejected,
            "API runtime cannot directly SELECT encrypted protocol credentials");

        await using var snapshot = apiConnection.CreateCommand();
        snapshot.CommandText = """
            SELECT count(*), count(*) FILTER (
                WHERE client_name IN ('owner.client01', 'tenanttwo.client01'))
              FROM socksdeck_protocol_config_snapshot();
            """;
        await using var reader = await snapshot.ExecuteReaderAsync();
        Check(await reader.ReadAsync(), "protocol config snapshot returns a result row");
        Check(reader.GetInt64(0) == 2,
            "protocol config snapshot excludes disabled and expired clients");
        Check(reader.GetInt64(1) == 2,
            "protocol config snapshot returns enabled clients across tenants");
    }

    private static async Task<Guid> ReadInstallationIdAsync(TestConnectionFactory factory)
    {
        await using var connection = await factory.OpenConnectionAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = "SELECT installation_id FROM socksdeck_local_auth_bootstrap WHERE singleton = TRUE;";
        return (Guid)(await command.ExecuteScalarAsync()
            ?? throw new InvalidOperationException("Local installation identifier is missing."));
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

    private sealed class ApiRoleConnectionFactory(ISocksDeckDbConnectionFactory inner)
        : ISocksDeckDbConnectionFactory
    {
        public async Task<System.Data.Common.DbConnection> OpenConnectionAsync(
            CancellationToken cancellationToken = default)
        {
            var connection = await inner.OpenConnectionAsync(cancellationToken);
            try
            {
                await using var command = connection.CreateCommand();
                command.CommandText = "SET ROLE socksdeck_api;";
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
