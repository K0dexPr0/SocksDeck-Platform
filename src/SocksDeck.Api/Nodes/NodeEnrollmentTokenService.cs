using System.Data.Common;
using System.Security.Cryptography;
using System.Text.Json;
using Npgsql;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Nodes;

public sealed record CreateNodeEnrollmentTokenRequest(string NodeName, int LifetimeMinutes = 15);

public sealed record IssuedNodeEnrollmentToken(
    Guid EnrollmentId, string NodeName, string Token, DateTimeOffset ExpiresAt);

public sealed class NodeEnrollmentConflictException(string message) : Exception(message);

/// <summary>
/// Issues a single-use enrollment secret. Only its SHA-256 hash is persisted;
/// the raw token is returned once and must never be logged or placed in a URL.
/// </summary>
public sealed class NodeEnrollmentTokenService(TenantMembershipResolver identities)
{
    public async Task<IssuedNodeEnrollmentToken> IssueAsync(
        TenantDatabaseSession session,
        string issuer,
        string subject,
        string nodeName,
        int lifetimeMinutes = 15,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(session);
        ValidateNodeName(nodeName);
        if (lifetimeMinutes is < 5 or > 60)
            throw new ArgumentOutOfRangeException(nameof(lifetimeMinutes),
                "Enrollment token lifetime must be between 5 and 60 minutes.");

        var actorIdentityId = await identities.ResolveIdentityIdAsync(
            session, issuer, subject, cancellationToken);

        if (await ExistsAsync(session, """
            SELECT EXISTS (
                SELECT 1 FROM socksdeck_nodes WHERE node_name = @node_name
            );
            """, nodeName, cancellationToken))
            throw new NodeEnrollmentConflictException("A node with this name already exists in the selected tenant.");

        await using (var revokeExpired = CreateCommand(session, """
            UPDATE socksdeck_node_enrollment_tokens
               SET revoked_at = clock_timestamp()
             WHERE node_name = @node_name
               AND consumed_at IS NULL
               AND revoked_at IS NULL
               AND expires_at <= clock_timestamp();
            """))
        {
            Add(revokeExpired, "node_name", nodeName);
            await revokeExpired.ExecuteNonQueryAsync(cancellationToken);
        }

        if (await ExistsAsync(session, """
            SELECT EXISTS (
                SELECT 1 FROM socksdeck_node_enrollment_tokens
                 WHERE node_name = @node_name
                   AND consumed_at IS NULL
                   AND revoked_at IS NULL
                   AND expires_at > clock_timestamp()
            );
            """, nodeName, cancellationToken))
            throw new NodeEnrollmentConflictException("An active enrollment token already exists for this node name.");

        await using var expiryCommand = CreateCommand(session,
            "SELECT clock_timestamp() + make_interval(mins => @lifetime_minutes);");
        Add(expiryCommand, "lifetime_minutes", lifetimeMinutes);
        var expiryValue = await expiryCommand.ExecuteScalarAsync(cancellationToken);
        var expiresAt = expiryValue switch
        {
            DateTimeOffset value => value,
            DateTime value when value.Kind == DateTimeKind.Utc => new DateTimeOffset(value),
            DateTime value => new DateTimeOffset(DateTime.SpecifyKind(value, DateTimeKind.Utc)),
            _ => throw new InvalidOperationException("Database did not return a valid enrollment expiry.")
        };

        var randomBytes = RandomNumberGenerator.GetBytes(32);
        var token = Convert.ToBase64String(randomBytes)
            .TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var tokenHash = SHA256.HashData(randomBytes);
        var enrollmentId = Guid.NewGuid();

        try
        {
            await using var insertToken = CreateCommand(session, """
                INSERT INTO socksdeck_node_enrollment_tokens
                    (enrollment_id, tenant_id, node_name, token_hash, created_by_identity_id, expires_at)
                VALUES
                    (@enrollment_id, @tenant_id, @node_name, @token_hash, @actor_identity_id, @expires_at);
                """);
            Add(insertToken, "enrollment_id", enrollmentId);
            Add(insertToken, "tenant_id", session.Membership.TenantId);
            Add(insertToken, "node_name", nodeName);
            Add(insertToken, "token_hash", tokenHash);
            Add(insertToken, "actor_identity_id", actorIdentityId);
            Add(insertToken, "expires_at", expiresAt);
            await insertToken.ExecuteNonQueryAsync(cancellationToken);
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.UniqueViolation &&
            exception.ConstraintName == "ux_socksdeck_node_enrollment_active_name")
        {
            throw new NodeEnrollmentConflictException("An active enrollment token already exists for this node name.");
        }

        var metadata = JsonSerializer.Serialize(new
        {
            nodeName,
            expiresAt
        });
        await using (var audit = CreateCommand(session, """
            INSERT INTO socksdeck_tenant_audit
                (audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata)
            VALUES
                (@audit_id, @tenant_id, @actor_identity_id,
                 'node.enrollment_token.created', 'node_enrollment_token',
                 @resource_id, CAST(@metadata AS jsonb));
            """))
        {
            Add(audit, "audit_id", Guid.NewGuid());
            Add(audit, "tenant_id", session.Membership.TenantId);
            Add(audit, "actor_identity_id", actorIdentityId);
            Add(audit, "resource_id", enrollmentId);
            Add(audit, "metadata", metadata);
            await audit.ExecuteNonQueryAsync(cancellationToken);
        }

        return new IssuedNodeEnrollmentToken(enrollmentId, nodeName, token, expiresAt);
    }

    private static async Task<bool> ExistsAsync(
        TenantDatabaseSession session, string sql, string nodeName, CancellationToken cancellationToken)
    {
        await using var command = CreateCommand(session, sql);
        Add(command, "node_name", nodeName);
        return (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    private static DbCommand CreateCommand(TenantDatabaseSession session, string sql)
    {
        var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = sql;
        return command;
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }

    private static void ValidateNodeName(string nodeName)
    {
        if (string.IsNullOrWhiteSpace(nodeName) || nodeName.Length > 128 ||
            !char.IsAsciiLetterOrDigit(nodeName[0]) ||
            nodeName.Any(character =>
                !char.IsAsciiLetterOrDigit(character) && character is not '-' and not '_' and not '.'))
            throw new ArgumentException(
                "Node name must start with an ASCII letter or digit and contain only letters, digits, dot, dash or underscore.",
                nameof(nodeName));
    }
}
