using System.Data;
using System.Data.Common;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace SocksDeck.Api.Operations;

/// <summary>Creates short-lived database connections. Production composition must supply a TLS-verified PostgreSQL provider.</summary>
public interface ISocksDeckDbConnectionFactory
{
    Task<DbConnection> OpenConnectionAsync(CancellationToken cancellationToken = default);
}

/// <summary>
/// PostgreSQL-backed approval store. Consumption is a single conditional UPDATE,
/// so concurrent API instances cannot consume the same approval twice.
/// </summary>
public sealed class PostgresServiceOperationApprovalStore(ISocksDeckDbConnectionFactory connections)
    : IServiceOperationApprovalStore
{
    public async Task<bool> TryCreateAsync(
        ServiceOperationApproval approval,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(approval);
        ValidateApproval(approval);
        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            INSERT INTO socksdeck_operation_approvals
                (approval_id, plan_id, target_unit, operation, configuration_sha256,
                 binding_sha256, approver_actor_id, created_at, expires_at, consumed_at)
            VALUES
                (@approval_id, @plan_id, @target_unit, @operation, @configuration_sha256,
                 @binding_sha256, @approver_actor_id, @created_at, @expires_at, NULL)
            ON CONFLICT DO NOTHING;
            """;
        Add(command, "approval_id", approval.ApprovalId);
        Add(command, "plan_id", approval.PlanId);
        Add(command, "target_unit", approval.TargetUnit);
        Add(command, "operation", (int)approval.Operation);
        Add(command, "configuration_sha256", approval.ConfigurationSha256.ToUpperInvariant());
        Add(command, "binding_sha256", approval.BindingSha256.ToUpperInvariant());
        Add(command, "approver_actor_id", approval.ApproverActorId);
        Add(command, "created_at", approval.CreatedAt.UtcDateTime);
        Add(command, "expires_at", approval.ExpiresAt.UtcDateTime);
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1;
    }

    public async Task<bool> TryConsumeAsync(
        Guid approvalId,
        string expectedBindingSha256,
        DateTimeOffset consumedAt,
        CancellationToken cancellationToken = default)
    {
        if (approvalId == Guid.Empty) throw new ArgumentException("A valid approval ID is required.", nameof(approvalId));
        ValidateHash(expectedBindingSha256, nameof(expectedBindingSha256));
        if (consumedAt.Offset != TimeSpan.Zero)
            throw new ArgumentException("Consumption time must be UTC.", nameof(consumedAt));

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            UPDATE socksdeck_operation_approvals
               SET consumed_at = @consumed_at
             WHERE approval_id = @approval_id
               AND binding_sha256 = @binding_sha256
               AND consumed_at IS NULL
               AND expires_at > @consumed_at;
            """;
        Add(command, "consumed_at", consumedAt.UtcDateTime);
        Add(command, "approval_id", approvalId);
        Add(command, "binding_sha256", expectedBindingSha256.ToUpperInvariant());
        return await command.ExecuteNonQueryAsync(cancellationToken) == 1;
    }

    private static void ValidateApproval(ServiceOperationApproval approval)
    {
        if (approval.ApprovalId == Guid.Empty || approval.PlanId == Guid.Empty)
            throw new ArgumentException("Approval and plan IDs must be valid.", nameof(approval));
        if (approval.TargetUnit != "socksdeck-api.service" ||
            !Enum.IsDefined(approval.Operation) ||
            approval.Operation == ServiceOperation.Status)
            throw new InvalidDataException("Only allowlisted mutating operations can be approved.");
        ValidateHash(approval.ConfigurationSha256, nameof(approval.ConfigurationSha256));
        ValidateHash(approval.BindingSha256, nameof(approval.BindingSha256));
        if (string.IsNullOrWhiteSpace(approval.ApproverActorId) || approval.ApproverActorId.Length > 200)
            throw new ArgumentException("A valid authenticated approver ID is required.", nameof(approval));
        if (approval.CreatedAt.Offset != TimeSpan.Zero || approval.ExpiresAt.Offset != TimeSpan.Zero ||
            approval.ExpiresAt <= approval.CreatedAt ||
            approval.ExpiresAt - approval.CreatedAt > TimeSpan.FromMinutes(15))
            throw new ArgumentException("Approval timestamps must be UTC and expiry must be within 15 minutes.", nameof(approval));
    }

    private static void ValidateHash(string value, string parameterName)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Length != 64 || !value.All(Uri.IsHexDigit))
            throw new ArgumentException("A 64-character SHA-256 fingerprint is required.", parameterName);
    }

    internal static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}

/// <summary>
/// PostgreSQL append-only audit writer with a serialized hash chain.
/// Database roles must deny UPDATE/DELETE on the audit table.
/// </summary>
public sealed class PostgresServiceOperationAuditWriter(ISocksDeckDbConnectionFactory connections)
    : IServiceOperationAuditWriter
{
    private const long AuditChainLockKey = 731942681;

    public async Task AppendAsync(ServiceOperationAuditEvent auditEvent,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(auditEvent);
        ValidateEvent(auditEvent);

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(IsolationLevel.ReadCommitted, cancellationToken);

        try
        {
            await using (var lockCommand = connection.CreateCommand())
            {
                lockCommand.Transaction = transaction;
                lockCommand.CommandText = "SELECT pg_advisory_xact_lock(@lock_key);";
                PostgresServiceOperationApprovalStore.Add(lockCommand, "lock_key", AuditChainLockKey);
                await lockCommand.ExecuteNonQueryAsync(cancellationToken);
            }

            string previousHash;
            await using (var previousCommand = connection.CreateCommand())
            {
                previousCommand.Transaction = transaction;
                previousCommand.CommandText = "SELECT event_sha256 FROM socksdeck_operation_audit ORDER BY sequence_id DESC LIMIT 1;";
                var value = await previousCommand.ExecuteScalarAsync(cancellationToken);
                previousHash = value as string ?? new string('0', 64);
            }

            var payload = JsonSerializer.Serialize(auditEvent);
            string canonicalPayload;
            await using (var canonicalCommand = connection.CreateCommand())
            {
                canonicalCommand.Transaction = transaction;
                canonicalCommand.CommandText = "SELECT CAST(@payload_json AS jsonb)::text;";
                PostgresServiceOperationApprovalStore.Add(canonicalCommand, "payload_json", payload);
                canonicalPayload = (string)(await canonicalCommand.ExecuteScalarAsync(cancellationToken)
                    ?? throw new InvalidOperationException("PostgreSQL did not return the canonical audit payload."));
            }
            var eventHash = ComputeEventHash(previousHash, canonicalPayload);
            await using (var insertCommand = connection.CreateCommand())
            {
                insertCommand.Transaction = transaction;
                insertCommand.CommandText = """
                    INSERT INTO socksdeck_operation_audit
                        (event_id, occurred_at, actor_id, event_type, plan_id, approval_id,
                         target_unit, operation, configuration_sha256, binding_sha256,
                         outcome, detail_code, previous_event_sha256, event_sha256, payload_json)
                    VALUES
                        (@event_id, @occurred_at, @actor_id, @event_type, @plan_id, @approval_id,
                         @target_unit, @operation, @configuration_sha256, @binding_sha256,
                         @outcome, @detail_code, @previous_hash, @event_hash, @payload_json::jsonb);
                    """;
                PostgresServiceOperationApprovalStore.Add(insertCommand, "event_id", auditEvent.EventId);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "occurred_at", auditEvent.OccurredAt.UtcDateTime);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "actor_id", auditEvent.ActorId);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "event_type", auditEvent.EventType);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "plan_id", auditEvent.PlanId);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "approval_id", (object?)auditEvent.ApprovalId ?? DBNull.Value);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "target_unit", auditEvent.TargetUnit);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "operation", (int)auditEvent.Operation);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "configuration_sha256", auditEvent.ConfigurationSha256.ToUpperInvariant());
                PostgresServiceOperationApprovalStore.Add(insertCommand, "binding_sha256", auditEvent.BindingSha256.ToUpperInvariant());
                PostgresServiceOperationApprovalStore.Add(insertCommand, "outcome", auditEvent.Outcome);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "detail_code", (object?)auditEvent.DetailCode ?? DBNull.Value);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "previous_hash", previousHash);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "event_hash", eventHash);
                PostgresServiceOperationApprovalStore.Add(insertCommand, "payload_json", payload);
                await insertCommand.ExecuteNonQueryAsync(cancellationToken);
            }

            await transaction.CommitAsync(cancellationToken);
        }
        catch
        {
            await transaction.RollbackAsync(CancellationToken.None);
            throw;
        }
    }

    private static string ComputeEventHash(string previousHash, string payload) =>
        Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(previousHash + "\n" + payload)));

    private static void ValidateEvent(ServiceOperationAuditEvent item)
    {
        if (item.EventId == Guid.Empty || item.PlanId == Guid.Empty ||
            string.IsNullOrWhiteSpace(item.ActorId) || item.ActorId.Length > 200 ||
            item.TargetUnit != "socksdeck-api.service" ||
            !Enum.IsDefined(item.Operation) || string.IsNullOrWhiteSpace(item.EventType) ||
            string.IsNullOrWhiteSpace(item.Outcome) || item.OccurredAt.Offset != TimeSpan.Zero)
            throw new ArgumentException("The audit event is incomplete or outside the operation allowlist.", nameof(item));
        if (item.EventType.Length > 80 || item.Outcome.Length > 80 ||
            (item.DetailCode?.Length ?? 0) > 120)
            throw new ArgumentException("Audit event fields exceed their allowed lengths.", nameof(item));
        if (item.ConfigurationSha256.Length != 64 || !item.ConfigurationSha256.All(Uri.IsHexDigit) ||
            item.BindingSha256.Length != 64 || !item.BindingSha256.All(Uri.IsHexDigit))
            throw new ArgumentException("Audit fingerprints must be SHA-256 values.", nameof(item));
    }
}
