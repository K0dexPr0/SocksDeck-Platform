using System.Data.Common;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Nodes;

public sealed record NodeLifecycleRequest(string Reason);

public sealed record NodeLifecycleResult(
    Guid NodeId,
    string PreviousStatus,
    string Status,
    DateTimeOffset UpdatedAt);

public sealed class NodeLifecycleConflictException(string message) : Exception(message);

/// <summary>
/// Applies audited, tenant-scoped node lifecycle transitions inside the request's
/// existing RLS transaction. It never deletes a node or changes proxy services.
/// </summary>
public sealed class NodeLifecycleService
{
    public Task<NodeLifecycleResult?> DisableAsync(
        TenantDatabaseSession session, Guid actorIdentityId, Guid nodeId, string reason,
        CancellationToken cancellationToken = default) =>
        TransitionAsync(session, actorIdentityId, nodeId, reason, "disabled", "node.disabled",
            current => current is "pending" or "online" or "offline", cancellationToken);

    public Task<NodeLifecycleResult?> EnableAsync(
        TenantDatabaseSession session, Guid actorIdentityId, Guid nodeId, string reason,
        CancellationToken cancellationToken = default) =>
        TransitionAsync(session, actorIdentityId, nodeId, reason, "offline", "node.enabled",
            current => current == "disabled", cancellationToken);

    public Task<NodeLifecycleResult?> RevokeAsync(
        TenantDatabaseSession session, Guid actorIdentityId, Guid nodeId, string reason,
        CancellationToken cancellationToken = default) =>
        TransitionAsync(session, actorIdentityId, nodeId, reason, "revoked", "node.revoked",
            current => current is "pending" or "online" or "offline" or "disabled", cancellationToken);

    private static async Task<NodeLifecycleResult?> TransitionAsync(
        TenantDatabaseSession session,
        Guid actorIdentityId,
        Guid nodeId,
        string reason,
        string targetStatus,
        string auditAction,
        Func<string, bool> isAllowed,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(session);
        if (actorIdentityId == Guid.Empty)
            throw new ArgumentException("A validated actor identity is required.", nameof(actorIdentityId));
        if (nodeId == Guid.Empty)
            throw new ArgumentException("A valid node ID is required.", nameof(nodeId));
        ValidateReason(reason);

        string previousStatus;
        await using (var lockCommand = session.Connection.CreateCommand())
        {
            lockCommand.Transaction = session.Transaction;
            lockCommand.CommandText = """
                SELECT status
                  FROM socksdeck_nodes
                 WHERE node_id = @node_id
                 FOR UPDATE;
                """;
            Add(lockCommand, "node_id", nodeId);
            var value = await lockCommand.ExecuteScalarAsync(cancellationToken);
            if (value is not string status)
                return null;
            previousStatus = status;
        }

        if (!isAllowed(previousStatus))
            throw new NodeLifecycleConflictException(
                $"Node transition from '{previousStatus}' to '{targetStatus}' is not permitted.");

        DateTimeOffset updatedAt;
        await using (var updateCommand = session.Connection.CreateCommand())
        {
            updateCommand.Transaction = session.Transaction;
            updateCommand.CommandText = """
                UPDATE socksdeck_nodes
                   SET status = @status,
                       updated_at = clock_timestamp()
                 WHERE node_id = @node_id
                RETURNING updated_at;
                """;
            Add(updateCommand, "status", targetStatus);
            Add(updateCommand, "node_id", nodeId);
            var updatedAtValue = await updateCommand.ExecuteScalarAsync(cancellationToken);
            updatedAt = updatedAtValue switch
            {
                DateTimeOffset dateTimeOffset => dateTimeOffset,
                DateTime dateTime => new DateTimeOffset(DateTime.SpecifyKind(dateTime, DateTimeKind.Utc)),
                _ => throw new InvalidOperationException("The locked node disappeared during lifecycle transition.")
            };
        }

        await using (var auditCommand = session.Connection.CreateCommand())
        {
            auditCommand.Transaction = session.Transaction;
            auditCommand.CommandText = """
                INSERT INTO socksdeck_tenant_audit
                    (audit_id, tenant_id, actor_identity_id, action, resource_type, resource_id, metadata)
                VALUES
                    (@audit_id, @tenant_id, @actor_id, @action, 'node', @node_id,
                     jsonb_build_object(
                         'previousStatus', @previous_status,
                         'newStatus', @new_status,
                         'reason', @reason
                     ));
                """;
            Add(auditCommand, "audit_id", Guid.NewGuid());
            Add(auditCommand, "tenant_id", session.Membership.TenantId);
            Add(auditCommand, "actor_id", actorIdentityId);
            Add(auditCommand, "action", auditAction);
            Add(auditCommand, "node_id", nodeId);
            Add(auditCommand, "previous_status", previousStatus);
            Add(auditCommand, "new_status", targetStatus);
            Add(auditCommand, "reason", reason.Trim());
            await auditCommand.ExecuteNonQueryAsync(cancellationToken);
        }

        return new NodeLifecycleResult(nodeId, previousStatus, targetStatus, updatedAt);
    }

    private static void ValidateReason(string reason)
    {
        if (string.IsNullOrWhiteSpace(reason) || reason.Trim().Length > 500 ||
            reason.Any(char.IsControl))
            throw new ArgumentException("A reason of 1–500 printable characters is required.", nameof(reason));
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
