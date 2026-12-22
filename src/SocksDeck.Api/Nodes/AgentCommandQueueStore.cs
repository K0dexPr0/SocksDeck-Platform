using System.Data.Common;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Nodes;

public sealed record EnqueueAgentCommandRequest(Guid IdempotencyKey, string Operation, JsonElement Arguments);
public sealed record EnqueuedAgentCommand(Guid CommandId, long SequenceNumber, string Operation, string Status, DateTimeOffset ExpiresAt);

/// <summary>
/// Creates typed, tenant-scoped read-only agent commands in the caller's existing
/// RLS transaction. The caller must already have Operate permission.
/// </summary>
public sealed class AgentCommandQueueStore
{
    private static readonly HashSet<string> AllowedOperations = new(StringComparer.Ordinal)
    {
        "host.services.list",
        "host.health.get",
        "agent.version.get"
    };

    public async Task<EnqueuedAgentCommand> EnqueueAsync(
        TenantDatabaseSession session,
        Guid actorIdentityId,
        Guid nodeId,
        EnqueueAgentCommandRequest request,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(session);
        ArgumentNullException.ThrowIfNull(request);
        if (actorIdentityId == Guid.Empty || nodeId == Guid.Empty ||
            request.IdempotencyKey == Guid.Empty)
            throw new ArgumentException("Actor, node and idempotency identifiers are required.");
        if (!AllowedOperations.Contains(request.Operation))
            throw new ArgumentException("Agent operation is not in the read-only allowlist.", nameof(request));
        if (request.Arguments.ValueKind != JsonValueKind.Object ||
            request.Arguments.EnumerateObject().Any())
            throw new ArgumentException("This read-only operation currently accepts an empty arguments object.", nameof(request));

        string nodeStatus;
        await using (var nodeCommand = session.Connection.CreateCommand())
        {
            nodeCommand.Transaction = session.Transaction;
            nodeCommand.CommandText = """
                SELECT status
                  FROM socksdeck_nodes
                 WHERE node_id = @node_id
                 FOR UPDATE;
                """;
            Add(nodeCommand, "node_id", nodeId);
            var value = await nodeCommand.ExecuteScalarAsync(cancellationToken);
            if (value is not string status)
                throw new KeyNotFoundException("Node was not found in the selected tenant.");
            nodeStatus = status;
        }

        if (nodeStatus is not ("pending" or "online" or "offline"))
            throw new InvalidOperationException("Commands cannot be queued for a disabled or revoked node.");

        await using (var existingCommand = session.Connection.CreateCommand())
        {
            existingCommand.Transaction = session.Transaction;
            existingCommand.CommandText = """
                SELECT command_id, sequence_number, operation, status, expires_at
                  FROM socksdeck_agent_commands
                 WHERE node_id = @node_id AND idempotency_key = @idempotency_key;
                """;
            Add(existingCommand, "node_id", nodeId);
            Add(existingCommand, "idempotency_key", request.IdempotencyKey);
            await using var reader = await existingCommand.ExecuteReaderAsync(cancellationToken);
            if (await reader.ReadAsync(cancellationToken))
            {
                if (!string.Equals(reader.GetString(2), request.Operation, StringComparison.Ordinal))
                    throw new InvalidOperationException("Idempotency key was already used for a different operation.");
                return new EnqueuedAgentCommand(
                    reader.GetGuid(0), reader.GetInt64(1), reader.GetString(2),
                    reader.GetString(3), reader.GetFieldValue<DateTimeOffset>(4));
            }
        }

        long sequence;
        await using (var sequenceCommand = session.Connection.CreateCommand())
        {
            sequenceCommand.Transaction = session.Transaction;
            sequenceCommand.CommandText = """
                SELECT COALESCE(MAX(sequence_number), 0) + 1
                  FROM socksdeck_agent_commands
                 WHERE node_id = @node_id;
                """;
            Add(sequenceCommand, "node_id", nodeId);
            sequence = Convert.ToInt64(await sequenceCommand.ExecuteScalarAsync(cancellationToken),
                System.Globalization.CultureInfo.InvariantCulture);
        }

        var commandId = Guid.NewGuid();
        const string argumentsJson = "{}";
        var payloadCanonical = $"SocksDeck-Command-v1\n{commandId:D}\n{nodeId:D}\n{sequence}\n{request.Operation}\n{argumentsJson}\n";
        var payloadHash = SHA256.HashData(Encoding.UTF8.GetBytes(payloadCanonical));
        DateTimeOffset expiresAt;
        await using (var insertCommand = session.Connection.CreateCommand())
        {
            insertCommand.Transaction = session.Transaction;
            insertCommand.CommandText = """
                INSERT INTO socksdeck_agent_commands
                    (command_id, tenant_id, node_id, sequence_number, idempotency_key,
                     operation, arguments, payload_sha256, status, created_by_identity_id,
                     created_at, not_before, expires_at)
                VALUES
                    (@command_id, @tenant_id, @node_id, @sequence_number, @idempotency_key,
                     @operation, @arguments::jsonb, @payload_sha256, 'pending', @actor_id,
                     clock_timestamp(), clock_timestamp(), clock_timestamp() + INTERVAL '5 minutes')
                RETURNING expires_at;
                """;
            Add(insertCommand, "command_id", commandId);
            Add(insertCommand, "tenant_id", session.Membership.TenantId);
            Add(insertCommand, "node_id", nodeId);
            Add(insertCommand, "sequence_number", sequence);
            Add(insertCommand, "idempotency_key", request.IdempotencyKey);
            Add(insertCommand, "operation", request.Operation);
            Add(insertCommand, "arguments", argumentsJson);
            Add(insertCommand, "payload_sha256", payloadHash);
            Add(insertCommand, "actor_id", actorIdentityId);
            expiresAt = (DateTimeOffset)(await insertCommand.ExecuteScalarAsync(cancellationToken)
                ?? throw new InvalidOperationException("Command insert did not return an expiry."));
        }

        await using (var auditCommand = session.Connection.CreateCommand())
        {
            auditCommand.Transaction = session.Transaction;
            auditCommand.CommandText = """
                INSERT INTO socksdeck_tenant_audit
                    (audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@audit_id, @tenant_id, @actor_id, 'node.agent.command.queued',
                     'agent_command', @command_id,
                     jsonb_build_object('nodeId', @node_id, 'operation', @operation,
                                        'sequenceNumber', @sequence_number));
                """;
            Add(auditCommand, "audit_id", Guid.NewGuid());
            Add(auditCommand, "tenant_id", session.Membership.TenantId);
            Add(auditCommand, "actor_id", actorIdentityId);
            Add(auditCommand, "command_id", commandId);
            Add(auditCommand, "node_id", nodeId);
            Add(auditCommand, "operation", request.Operation);
            Add(auditCommand, "sequence_number", sequence);
            await auditCommand.ExecuteNonQueryAsync(cancellationToken);
        }

        return new EnqueuedAgentCommand(commandId, sequence, request.Operation, "pending", expiresAt);
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
