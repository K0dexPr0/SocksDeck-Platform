using Npgsql;
using System.Text.Json;
using SocksDeck.Agent.Protocol;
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
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_node_enrollment_tokens
                (enrollment_id, tenant_id, node_name, token_hash, created_at, expires_at)
            VALUES (@enrollment_id, @tenant_id, 'edge-expired', @token_hash,
                    now() - interval '2 hours', now() - interval '1 hour');
            """, ("enrollment_id", Guid.NewGuid()), ("tenant_id", tenantA),
            ("token_hash", SHA256.HashData(Guid.NewGuid().ToByteArray())));

        var identityA = await ResolveIdentityAsync(connection, transaction, "https://id.example.test/", "user-alpha");
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_tenant_memberships (tenant_id, identity_id, role, status)
            VALUES (@tenant_id, @identity_id, 'owner', 'active');
            """, ("tenant_id", tenantA), ("identity_id", identityA));

        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_proxy_inbounds
                (inbound_id, tenant_id, protocol, listen_address, listen_port, created_by_identity_id)
            VALUES (@inbound_id, @tenant_id, 'socks5', '127.0.0.1'::inet, 18080, @actor_id);
            """, ("inbound_id", Guid.NewGuid()), ("tenant_id", tenantA), ("actor_id", identityA));
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_proxy_clients
                (client_id, tenant_id, username, engine_password_hash,
                 allow_socks5, allow_http_connect, daily_quota_mb, created_by_identity_id)
            VALUES (@client_id, @tenant_id, 'tenant_alpha_proxy',
                    'CR:$3$0123456789abcdef$./0123456789ABCDEFGHIJ',
                    TRUE, TRUE, 100, @actor_id);
            """, ("client_id", Guid.NewGuid()), ("tenant_id", tenantA), ("actor_id", identityA));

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

        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_proxy_inbounds
                (inbound_id, tenant_id, protocol, listen_address, listen_port, created_by_identity_id)
            VALUES (@inbound_id, @tenant_id, 'http_connect', '127.0.0.1'::inet, 18081, @actor_id);
            """, ("inbound_id", Guid.NewGuid()), ("tenant_id", tenantB), ("actor_id", identityB));
        await ExecuteAsync(connection, transaction, """
            INSERT INTO socksdeck_proxy_clients
                (client_id, tenant_id, username, engine_password_hash,
                 allow_socks5, allow_http_connect, daily_quota_mb, created_by_identity_id)
            VALUES (@client_id, @tenant_id, 'tenant_bravo_proxy',
                    'CR:$3$0123456789abcdef$./0123456789ABCDEFGHIJ',
                    FALSE, TRUE, 200, @actor_id);
            """, ("client_id", Guid.NewGuid()), ("tenant_id", tenantB), ("actor_id", identityB));

        await SetTenantAsync(connection, transaction, tenantA);
        var visibleTenants = await ScalarIntAsync(connection, transaction,
            "SELECT count(*) FROM socksdeck_tenants;");
        var visibleMemberships = await ScalarIntAsync(connection, transaction,
            "SELECT count(*) FROM socksdeck_tenant_memberships;");
        var visibleProxyInbounds = await ScalarIntAsync(connection, transaction,
            "SELECT count(*) FROM socksdeck_proxy_inbounds;");
        var visibleProxyClients = await ScalarIntAsync(connection, transaction,
            "SELECT count(*) FROM socksdeck_proxy_clients;");
        Check(visibleTenants == 1, "RLS exposes only the active tenant");
        Check(visibleMemberships == 3, "RLS exposes only memberships in the active tenant, including suspended records for administrative review");
        Check(visibleProxyInbounds == 1, "proxy inbound RLS exposes only the active tenant's listeners");
        Check(visibleProxyClients == 1, "proxy client RLS exposes only the active tenant's credentials");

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
        var hiddenAuditWithoutContext = await ScalarIntAsync(noContextConnection, noContextTransaction,
            "SELECT count(*) FROM socksdeck_tenant_audit;");
        var hiddenProxyInboundsWithoutContext = await ScalarIntAsync(noContextConnection, noContextTransaction,
            "SELECT count(*) FROM socksdeck_proxy_inbounds;");
        var hiddenProxyClientsWithoutContext = await ScalarIntAsync(noContextConnection, noContextTransaction,
            "SELECT count(*) FROM socksdeck_proxy_clients;");
        Check(hiddenWithoutContext == 0, "RLS denies tenant visibility when no tenant context is set");
        Check(hiddenNodesWithoutContext == 0, "RLS denies node visibility when no tenant context is set");
        Check(hiddenTokensWithoutContext == 0, "RLS denies enrollment-token visibility when no tenant context is set");
        Check(hiddenAuditWithoutContext == 0, "RLS denies tenant audit visibility when no tenant context is set");
        Check(hiddenProxyInboundsWithoutContext == 0, "proxy inbound RLS denies visibility without tenant context");
        Check(hiddenProxyClientsWithoutContext == 0, "proxy client RLS denies visibility without tenant context");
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

        await using var crossProxyConnection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var crossProxyTransaction = (NpgsqlTransaction)await crossProxyConnection.BeginTransactionAsync();
        await ExecuteAsync(crossProxyConnection, crossProxyTransaction, "SET LOCAL ROLE socksdeck_runtime;");
        await SetTenantAsync(crossProxyConnection, crossProxyTransaction, tenantA);
        var crossTenantProxyWriteRejected = false;
        try
        {
            await ExecuteAsync(crossProxyConnection, crossProxyTransaction, """
                INSERT INTO socksdeck_proxy_inbounds
                    (inbound_id, tenant_id, protocol, listen_address, listen_port, created_by_identity_id)
                VALUES (@inbound_id, @tenant_id, 'socks5', '127.0.0.1'::inet, 18082, @actor_id);
                """, ("inbound_id", Guid.NewGuid()), ("tenant_id", tenantB), ("actor_id", identityA));
        }
        catch (PostgresException exception) when (exception.SqlState == "42501")
        {
            crossTenantProxyWriteRejected = true;
        }
        finally
        {
            await crossProxyTransaction.RollbackAsync();
        }
        Check(crossTenantProxyWriteRejected, "proxy inbound RLS rejects cross-tenant writes");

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

        await using var partialKeyConnection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var partialKeyTransaction = (NpgsqlTransaction)await partialKeyConnection.BeginTransactionAsync();
        await ExecuteAsync(partialKeyConnection, partialKeyTransaction, "SET LOCAL ROLE socksdeck_runtime;");
        await SetTenantAsync(partialKeyConnection, partialKeyTransaction, tenantA);
        var partialKeyRejected = false;
        try
        {
            await ExecuteAsync(partialKeyConnection, partialKeyTransaction, """
                INSERT INTO socksdeck_nodes
                    (node_id, tenant_id, node_name, platform, architecture, agent_public_key_spki, agent_key_fingerprint)
                VALUES (@node_id, @tenant_id, 'partial-key', 'linux', 'x64', decode(repeat('ab', 80), 'hex'), NULL);
                """, ("node_id", Guid.NewGuid()), ("tenant_id", tenantA));
        }
        catch (PostgresException exception) when (exception.SqlState == "23514")
        {
            partialKeyRejected = true;
        }
        finally
        {
            await partialKeyTransaction.RollbackAsync();
        }
        Check(partialKeyRejected, "node schema rejects partially populated public-key identity fields");

        await using var crossAuditConnection = (NpgsqlConnection)await factory.OpenConnectionAsync();
        await using var crossAuditTransaction = (NpgsqlTransaction)await crossAuditConnection.BeginTransactionAsync();
        await ExecuteAsync(crossAuditConnection, crossAuditTransaction, "SET LOCAL ROLE socksdeck_runtime;");
        await SetTenantAsync(crossAuditConnection, crossAuditTransaction, tenantA);
        var crossTenantAuditWriteRejected = false;
        try
        {
            await ExecuteAsync(crossAuditConnection, crossAuditTransaction, """
                INSERT INTO socksdeck_tenant_audit
                    (audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata)
                VALUES (@audit_id, @tenant_id, @actor_id, 'test.cross_tenant', 'test', @resource_id, '{}'::jsonb);
                """, ("audit_id", Guid.NewGuid()), ("tenant_id", tenantB),
                ("actor_id", identityA), ("resource_id", Guid.NewGuid()));
        }
        catch (PostgresException exception) when (exception.SqlState == "42501")
        {
            crossTenantAuditWriteRejected = true;
        }
        finally
        {
            await crossAuditTransaction.RollbackAsync();
        }
        Check(crossTenantAuditWriteRejected, "tenant audit RLS rejects cross-tenant writes");

        var runtimeFactory = new RuntimeRoleConnectionFactory(factory);
        await using (var runtimeReadinessConnection = await runtimeFactory.OpenConnectionAsync())
        {
            Check(await PostgresSchemaReadiness.IsReadyAsync(runtimeReadinessConnection),
                "restricted runtime role can evaluate schema readiness without elevated privileges");
        }
        var resolver = new TenantMembershipResolver(runtimeFactory);
        var enrollmentService = new NodeEnrollmentTokenService(resolver);
        IssuedNodeEnrollmentToken issuedEnrollment;
        var issueSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (issueSession)
        {
            issuedEnrollment = await enrollmentService.IssueAsync(
                issueSession, "https://id.example.test/", "user-alpha", "edge-enroll-01", 15);
            await issueSession.CommitAsync();
        }

        Check(issuedEnrollment.Token.Length == 43 &&
            issuedEnrollment.Token.All(character => char.IsAsciiLetterOrDigit(character) || character is '-' or '_'),
            "enrollment secret is a 256-bit base64url token");
        Check(issuedEnrollment.ExpiresAt > DateTimeOffset.UtcNow.AddMinutes(4) &&
            issuedEnrollment.ExpiresAt < DateTimeOffset.UtcNow.AddMinutes(16),
            "enrollment token expiry is bounded by the requested lifetime");

        var decodedToken = DecodeBase64Url(issuedEnrollment.Token);
        Check(decodedToken.Length == 32, "enrollment token decodes to 32 cryptographically random bytes");
        var expectedTokenHash = SHA256.HashData(decodedToken);

        var verifyEnrollmentSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (verifyEnrollmentSession)
        {
            await using var storedHashCommand = verifyEnrollmentSession.Connection.CreateCommand();
            storedHashCommand.Transaction = verifyEnrollmentSession.Transaction;
            storedHashCommand.CommandText = """
                SELECT token_hash FROM socksdeck_node_enrollment_tokens
                 WHERE enrollment_id = @enrollment_id;
                """;
            AddParameter(storedHashCommand, "enrollment_id", issuedEnrollment.EnrollmentId);
            var storedHash = (byte[]?)await storedHashCommand.ExecuteScalarAsync();
            Check(storedHash is not null && storedHash.SequenceEqual(expectedTokenHash),
                "database stores only SHA-256(token bytes), not the raw enrollment token");

            await using var auditCommand = verifyEnrollmentSession.Connection.CreateCommand();
            auditCommand.Transaction = verifyEnrollmentSession.Transaction;
            auditCommand.CommandText = """
                SELECT count(*) FROM socksdeck_tenant_audit
                 WHERE tenant_id = @tenant_id
                   AND actor_identity_id = socksdeck_resolve_external_identity(@issuer, @subject)
                   AND action = 'node.enrollment_token.created'
                   AND resource_id = @resource_id
                   AND metadata::text NOT LIKE '%' || @raw_token || '%';
                """;
            AddParameter(auditCommand, "tenant_id", tenantA);
            AddParameter(auditCommand, "issuer", "https://id.example.test/");
            AddParameter(auditCommand, "subject", "user-alpha");
            AddParameter(auditCommand, "resource_id", issuedEnrollment.EnrollmentId);
            AddParameter(auditCommand, "raw_token", issuedEnrollment.Token);
            Check(Convert.ToInt32(await auditCommand.ExecuteScalarAsync()) == 1,
                "tenant audit records actor and enrollment event without storing the raw token");
        }

        var duplicateIssueRejected = false;
        var duplicateIssueSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (duplicateIssueSession)
        {
            try
            {
                await enrollmentService.IssueAsync(
                    duplicateIssueSession, "https://id.example.test/", "user-alpha", "edge-enroll-01", 15);
            }
            catch (NodeEnrollmentConflictException)
            {
                duplicateIssueRejected = true;
            }
        }
        Check(duplicateIssueRejected, "only one active enrollment token can exist for a tenant/node name");

        var expiredReplacementSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (expiredReplacementSession)
        {
            await enrollmentService.IssueAsync(
                expiredReplacementSession, "https://id.example.test/", "user-alpha", "edge-expired", 15);
            await expiredReplacementSession.CommitAsync();
        }

        var expiredVerificationSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (expiredVerificationSession)
        {
            var revokedExpired = await ScalarIntAsync(expiredVerificationSession.Connection, expiredVerificationSession.Transaction, """
                SELECT count(*) FROM socksdeck_node_enrollment_tokens
                 WHERE node_name = 'edge-expired' AND revoked_at IS NOT NULL
                   AND consumed_at IS NULL;
                """);
            var activeReplacement = await ScalarIntAsync(expiredVerificationSession.Connection, expiredVerificationSession.Transaction, """
                SELECT count(*) FROM socksdeck_node_enrollment_tokens
                 WHERE node_name = 'edge-expired' AND revoked_at IS NULL
                   AND consumed_at IS NULL AND expires_at > clock_timestamp();
                """);
            Check(revokedExpired == 1 && activeReplacement == 1,
                "expired enrollment token is revoked before a replacement becomes active");
        }

        var concurrentSessionOne = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        var concurrentSessionTwo = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (concurrentSessionOne)
        await using (concurrentSessionTwo)
        {
            async Task<bool> TryIssueConcurrentAsync(TenantDatabaseSession session)
            {
                try
                {
                    await enrollmentService.IssueAsync(
                        session, "https://id.example.test/", "user-alpha", "edge-concurrent", 15);
                    await session.CommitAsync();
                    return true;
                }
                catch (NodeEnrollmentConflictException)
                {
                    return false;
                }
            }

            var outcomes = await Task.WhenAll(
                TryIssueConcurrentAsync(concurrentSessionOne),
                TryIssueConcurrentAsync(concurrentSessionTwo));
            Check(outcomes.Count(success => success) == 1,
                "concurrent token issuance for the same tenant/node name has exactly one winner");
        }

        var invalidNameRejected = false;
        var invalidNameSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (invalidNameSession)
        {
            try
            {
                await enrollmentService.IssueAsync(
                    invalidNameSession, "https://id.example.test/", "user-alpha", "invalid node name", 15);
            }
            catch (ArgumentException)
            {
                invalidNameRejected = true;
            }
        }
        Check(invalidNameRejected, "invalid node names are rejected before token creation");

        using var agentKey = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var agentPublicKey = agentKey.ExportSubjectPublicKeyInfo();
        var agentFingerprint = Convert.ToHexString(SHA256.HashData(agentPublicKey)).ToLowerInvariant();
        var agentEnrollmentService = new AgentEnrollmentService(runtimeFactory);
        var fingerprintMismatchRejected = false;
        try
        {
            await agentEnrollmentService.EnrollAsync(
                expectedTokenHash, "edge-enroll-01", "linux", "x64", "1.0.0",
                agentPublicKey, new string('0', 64));
        }
        catch (ArgumentException)
        {
            fingerprintMismatchRejected = true;
        }
        Check(fingerprintMismatchRejected, "enrollment service independently verifies the public-key fingerprint");

        var agentEnrollment = await agentEnrollmentService.EnrollAsync(
            expectedTokenHash, "edge-enroll-01", "linux", "x64", "1.0.0",
            agentPublicKey, agentFingerprint);
        Check(agentEnrollment is not null, "valid enrollment token atomically creates a pending node with its public key");
        var enrolledNodeId = agentEnrollment?.NodeId
            ?? throw new InvalidOperationException("Agent enrollment test did not return a node ID.");

        var heartbeatService = new AgentHeartbeatService(runtimeFactory);
        var heartbeatTimestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var heartbeatNonceBytes = RandomNumberGenerator.GetBytes(24);
        var heartbeatNonce = Convert.ToBase64String(heartbeatNonceBytes)
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var heartbeatCanonical = AgentHeartbeatService.CreateCanonicalMessage(
            enrolledNodeId, heartbeatTimestamp, heartbeatNonce);
        var heartbeatSignature = agentKey.SignData(
            System.Text.Encoding.UTF8.GetBytes(heartbeatCanonical),
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);
        var heartbeatSignatureText = Convert.ToBase64String(heartbeatSignature)
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var heartbeatHeaders = new AgentHeartbeatHeaders(
            enrolledNodeId.ToString("D"), heartbeatTimestamp.ToString(),
            heartbeatNonce, heartbeatSignatureText);
        var concurrentHeartbeatResults = await Task.WhenAll(
            heartbeatService.TryAcceptAsync(heartbeatHeaders),
            heartbeatService.TryAcceptAsync(heartbeatHeaders));
        Check(concurrentHeartbeatResults.Count(accepted => accepted) == 1,
            "concurrent requests with the same signed nonce have exactly one accepted heartbeat");

        var telemetryPayload = JsonSerializer.SerializeToUtf8Bytes(new
        {
            collectedAt = DateTimeOffset.UtcNow,
            hostname = "edge-telemetry-01",
            operatingSystem = "Ubuntu 24.04 LTS",
            distribution = "ubuntu",
            distributionVersion = "24.04",
            architecture = "x64",
            logicalProcessorCount = 4,
            memory = new { totalBytes = 16_000_000_000L, availableBytes = 8_000_000_000L, source = "test" },
            disks = new[]
            {
                new { mountPoint = "/", fileSystem = "ext4", totalBytes = 100_000_000_000L, availableBytes = 50_000_000_000L }
            },
            networkInterfaceCount = 2,
            systemd = new { status = "available", runningServices = new[] { "ssh.service", "socksdeck-agent.service" } }
        }, new JsonSerializerOptions(JsonSerializerDefaults.Web));
        var signedTelemetry = AgentRequestSigner.CreateTelemetry(agentKey, enrolledNodeId, telemetryPayload);
        var telemetryHeaders = new AgentTelemetryHeaders(
            enrolledNodeId.ToString("D"), signedTelemetry.Timestamp,
            signedTelemetry.Nonce, signedTelemetry.Signature);
        var telemetryService = new AgentTelemetryService(runtimeFactory);
        Check(await telemetryService.TryAcceptAsync(telemetryHeaders, telemetryPayload),
            "valid body-bound P-256 telemetry is accepted and persisted for the registered node");
        Check(!await telemetryService.TryAcceptAsync(telemetryHeaders, telemetryPayload),
            "a telemetry nonce cannot be replayed");
        var tamperedTelemetry = telemetryPayload.Concat(new byte[] { (byte)' ' }).ToArray();
        Check(!await telemetryService.TryAcceptAsync(telemetryHeaders, tamperedTelemetry),
            "telemetry signature is bound to the exact request body bytes");

        var invalidSignatureNonce = Convert.ToBase64String(RandomNumberGenerator.GetBytes(24))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var invalidSignatureCanonical = AgentHeartbeatService.CreateCanonicalMessage(
            enrolledNodeId, heartbeatTimestamp, invalidSignatureNonce);
        using var unregisteredKey = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var invalidSignature = unregisteredKey.SignData(
            System.Text.Encoding.UTF8.GetBytes(invalidSignatureCanonical),
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);
        var invalidSignatureHeaders = new AgentHeartbeatHeaders(
            enrolledNodeId.ToString("D"), heartbeatTimestamp.ToString(), invalidSignatureNonce,
            Convert.ToBase64String(invalidSignature).TrimEnd('=').Replace('+', '-').Replace('/', '_'));
        Check(!await heartbeatService.TryAcceptAsync(invalidSignatureHeaders),
            "a signature from an unregistered key cannot authenticate a node");

        var staleTimestamp = heartbeatTimestamp - 120;
        var staleNonce = Convert.ToBase64String(RandomNumberGenerator.GetBytes(24))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var staleCanonical = AgentHeartbeatService.CreateCanonicalMessage(
            enrolledNodeId, staleTimestamp, staleNonce);
        var staleSignature = agentKey.SignData(
            System.Text.Encoding.UTF8.GetBytes(staleCanonical),
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);
        var staleHeaders = new AgentHeartbeatHeaders(
            enrolledNodeId.ToString("D"), staleTimestamp.ToString(), staleNonce,
            Convert.ToBase64String(staleSignature).TrimEnd('=').Replace('+', '-').Replace('/', '_'));
        Check(!await heartbeatService.TryAcceptAsync(staleHeaders),
            "a correctly signed but stale heartbeat is rejected before nonce persistence");

        var replayedEnrollment = await agentEnrollmentService.EnrollAsync(
            expectedTokenHash, "edge-enroll-01", "linux", "x64", "1.0.0",
            agentPublicKey, agentFingerprint);
        Check(replayedEnrollment is null, "consumed enrollment token cannot be replayed");

        IssuedNodeEnrollmentToken duplicateKeyToken;
        var duplicateKeyIssueSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (duplicateKeyIssueSession)
        {
            duplicateKeyToken = await enrollmentService.IssueAsync(
                duplicateKeyIssueSession, "https://id.example.test/", "user-alpha", "edge-dup-key", 15);
            await duplicateKeyIssueSession.CommitAsync();
        }

        var duplicateKeyRejected = false;
        var duplicateKeyBytes = DecodeBase64Url(duplicateKeyToken.Token);
        try
        {
            await agentEnrollmentService.EnrollAsync(
                SHA256.HashData(duplicateKeyBytes), "edge-dup-key", "linux", "x64", "1.0.0",
                agentPublicKey, agentFingerprint);
        }
        catch (AgentEnrollmentConflictException)
        {
            duplicateKeyRejected = true;
        }
        Check(duplicateKeyRejected, "an already registered public-key fingerprint cannot enroll a second node");

        var verifyAgentSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (verifyAgentSession)
        {
            await using var nodeKeyCommand = verifyAgentSession.Connection.CreateCommand();
            nodeKeyCommand.Transaction = verifyAgentSession.Transaction;
            nodeKeyCommand.CommandText = """
                SELECT agent_public_key_spki, agent_key_fingerprint, status
                  FROM socksdeck_nodes WHERE node_id = @node_id;
                """;
            AddParameter(nodeKeyCommand, "node_id", agentEnrollment!.NodeId);
            await using (var nodeKeyReader = await nodeKeyCommand.ExecuteReaderAsync())
            {
                Check(await nodeKeyReader.ReadAsync(), "enrolled node is visible in its owning tenant");
                Check(nodeKeyReader.GetFieldValue<byte[]>(0).SequenceEqual(agentPublicKey) &&
                    nodeKeyReader.GetString(1) == agentFingerprint &&
                    nodeKeyReader.GetString(2) == "online",
                    "node stores the exact P-256 SPKI fingerprint and becomes online only after authenticated heartbeat");
            }

            await using var consumedCommand = verifyAgentSession.Connection.CreateCommand();
            consumedCommand.Transaction = verifyAgentSession.Transaction;
            consumedCommand.CommandText = """
                SELECT count(*) FROM socksdeck_node_enrollment_tokens
                 WHERE enrollment_id = @enrollment_id AND consumed_at IS NOT NULL;
                """;
            AddParameter(consumedCommand, "enrollment_id", issuedEnrollment.EnrollmentId);
            Check(Convert.ToInt32(await consumedCommand.ExecuteScalarAsync()) == 1,
                "agent enrollment consumes the token exactly once");

            await using var duplicateTokenCommand = verifyAgentSession.Connection.CreateCommand();
            duplicateTokenCommand.Transaction = verifyAgentSession.Transaction;
            duplicateTokenCommand.CommandText = """
                SELECT count(*) FROM socksdeck_node_enrollment_tokens
                 WHERE enrollment_id = @enrollment_id AND consumed_at IS NULL;
                """;
            AddParameter(duplicateTokenCommand, "enrollment_id", duplicateKeyToken.EnrollmentId);
            Check(Convert.ToInt32(await duplicateTokenCommand.ExecuteScalarAsync()) == 1,
                "failed duplicate-key enrollment rolls back token consumption atomically");

            await using var agentAuditCommand = verifyAgentSession.Connection.CreateCommand();
            agentAuditCommand.Transaction = verifyAgentSession.Transaction;
            agentAuditCommand.CommandText = """
                SELECT count(*) FROM socksdeck_tenant_audit
                 WHERE action = 'node.agent.enrolled' AND resource_id = @node_id
                   AND metadata::text NOT LIKE '%' || @raw_token || '%';
                """;
            AddParameter(agentAuditCommand, "node_id", agentEnrollment.NodeId);
            AddParameter(agentAuditCommand, "raw_token", issuedEnrollment.Token);
            Check(Convert.ToInt32(await agentAuditCommand.ExecuteScalarAsync()) == 1,
                "agent enrollment is audited without persisting the raw token");
        }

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
            Check(nodesA.Count == 3 && nodesA.Select(item => item.NodeId).ToHashSet().SetEquals(new[] { nodeA1, nodeA2, agentEnrollment!.NodeId }),
                "node inventory returns only nodes belonging to tenant A");
            Check(nodesA.Single(item => item.NodeId == agentEnrollment!.NodeId).Status == "online" &&
                nodesA.Where(item => item.NodeId != agentEnrollment.NodeId).All(item => item.Status == "pending"),
                "only the node with a verified heartbeat transitions from pending to online");
            var telemetryNode = nodesA.Single(item => item.NodeId == agentEnrollment!.NodeId);
            Check(telemetryNode.TelemetrySnapshot.HasValue &&
                telemetryNode.TelemetrySnapshot.Value.GetProperty("hostname").GetString() == "edge-telemetry-01" &&
                telemetryNode.TelemetryCollectedAt.HasValue,
                "tenant-scoped node inventory returns the latest authenticated telemetry snapshot");
            var tenantATokens = await ScalarIntAsync(sessionA.Connection, sessionA.Transaction,
                "SELECT count(*) FROM socksdeck_node_enrollment_tokens;");
            var tenantAAudit = await ScalarIntAsync(sessionA.Connection, sessionA.Transaction,
                "SELECT count(*) FROM socksdeck_tenant_audit;");
            Check(tenantATokens == 6, "enrollment-token hashes are visible only within tenant A context");
            Check(tenantAAudit == 5, "four token issuances and one agent enrollment append five tenant audit events");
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
            var tenantBAudit = await ScalarIntAsync(sessionB.Connection, sessionB.Transaction,
                "SELECT count(*) FROM socksdeck_tenant_audit;");
            Check(tenantBTokens == 1, "enrollment-token hashes are isolated to tenant B context");
            Check(tenantBAudit == 0, "tenant audit records are isolated from other organizations");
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

        var lifecycle = new NodeLifecycleService();
        var disableSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (disableSession)
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                disableSession, "https://id.example.test/", "user-alpha");
            var disabled = await lifecycle.DisableAsync(
                disableSession, actorId, enrolledNodeId, "Agent credential review");
            Check(disabled is not null && disabled.PreviousStatus == "online" && disabled.Status == "disabled",
                "owner can disable an enrolled node and the previous state is captured");
            await disableSession.CommitAsync();
        }

        var disabledHeartbeatNonce = Convert.ToBase64String(RandomNumberGenerator.GetBytes(24))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var disabledHeartbeatTimestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var disabledHeartbeatCanonical = AgentHeartbeatService.CreateCanonicalMessage(
            enrolledNodeId, disabledHeartbeatTimestamp, disabledHeartbeatNonce);
        var disabledHeartbeatSignature = agentKey.SignData(
            System.Text.Encoding.UTF8.GetBytes(disabledHeartbeatCanonical),
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);
        Check(!await heartbeatService.TryAcceptAsync(new AgentHeartbeatHeaders(
            enrolledNodeId.ToString("D"), disabledHeartbeatTimestamp.ToString(), disabledHeartbeatNonce,
            Convert.ToBase64String(disabledHeartbeatSignature).TrimEnd('=').Replace('+', '-').Replace('/', '_'))),
            "disabled nodes cannot authenticate another heartbeat");

        var enableSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (enableSession)
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                enableSession, "https://id.example.test/", "user-alpha");
            var enabled = await lifecycle.EnableAsync(
                enableSession, actorId, enrolledNodeId, "Review completed");
            Check(enabled is not null && enabled.PreviousStatus == "disabled" && enabled.Status == "offline",
                "owner can re-enable a disabled node, requiring a fresh heartbeat to return online");
            await enableSession.CommitAsync();
        }

        var revokeSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (revokeSession)
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                revokeSession, "https://id.example.test/", "user-alpha");
            var revoked = await lifecycle.RevokeAsync(
                revokeSession, actorId, enrolledNodeId, "Node permanently retired");
            Check(revoked is not null && revoked.PreviousStatus == "offline" && revoked.Status == "revoked",
                "owner can irreversibly revoke a node");
            await revokeSession.CommitAsync();
        }

        var revokedHeartbeatNonce = Convert.ToBase64String(RandomNumberGenerator.GetBytes(24))
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var revokedHeartbeatTimestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var revokedHeartbeatCanonical = AgentHeartbeatService.CreateCanonicalMessage(
            enrolledNodeId, revokedHeartbeatTimestamp, revokedHeartbeatNonce);
        var revokedHeartbeatSignature = agentKey.SignData(
            System.Text.Encoding.UTF8.GetBytes(revokedHeartbeatCanonical),
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);
        Check(!await heartbeatService.TryAcceptAsync(new AgentHeartbeatHeaders(
            enrolledNodeId.ToString("D"), revokedHeartbeatTimestamp.ToString(), revokedHeartbeatNonce,
            Convert.ToBase64String(revokedHeartbeatSignature).TrimEnd('=').Replace('+', '-').Replace('/', '_'))),
            "revoked nodes cannot authenticate future heartbeats");

        var terminalSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (terminalSession)
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                terminalSession, "https://id.example.test/", "user-alpha");
            var terminalTransitionRejected = false;
            try
            {
                await lifecycle.EnableAsync(
                    terminalSession, actorId, enrolledNodeId, "Attempt to restore revoked node");
            }
            catch (NodeLifecycleConflictException)
            {
                terminalTransitionRejected = true;
            }
            Check(terminalTransitionRejected, "revocation is terminal and cannot be undone by enable");
        }

        var crossTenantLifecycleSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-bravo", tenantB);
        await using (crossTenantLifecycleSession)
        {
            var actorId = await resolver.ResolveIdentityIdAsync(
                crossTenantLifecycleSession, "https://id.example.test/", "user-bravo");
            var crossTenantResult = await lifecycle.DisableAsync(
                crossTenantLifecycleSession, actorId, nodeA1, "Cross-tenant isolation test");
            Check(crossTenantResult is null,
                "a tenant administrator cannot find or modify another tenant's node by UUID");
        }

        var lifecycleAuditSession = await resolver.OpenTenantSessionAsync(
            "https://id.example.test/", "user-alpha", tenantA);
        await using (lifecycleAuditSession)
        {
            var lifecycleAuditCount = await ScalarIntAsync(
                lifecycleAuditSession.Connection, lifecycleAuditSession.Transaction,
                "SELECT count(*) FROM socksdeck_tenant_audit WHERE action IN ('node.disabled', 'node.enabled', 'node.revoked');");
            Check(lifecycleAuditCount == 3,
                "disable, enable and revoke transitions each append an audit event in the same tenant transaction");
        }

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

    private static byte[] DecodeBase64Url(string token)
    {
        var base64 = token.Replace('-', '+').Replace('_', '/');
        base64 += new string('=', (4 - base64.Length % 4) % 4);
        return Convert.FromBase64String(base64);
    }

    private static void AddParameter(System.Data.Common.DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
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
