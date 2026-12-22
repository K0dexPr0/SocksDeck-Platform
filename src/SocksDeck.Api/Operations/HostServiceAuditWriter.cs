using System.Data.Common;

namespace SocksDeck.Api.Operations;

public sealed record HostServiceAuditEvent(
    Guid EventId,
    DateTimeOffset OccurredAt,
    string ActorIssuer,
    string ActorSubject,
    string Operation,
    string ServiceName,
    string Reason,
    string Outcome,
    string? DetailCode);

public sealed class HostServiceAuditWriter(ISocksDeckDbConnectionFactory connections)
{
    public async Task AppendAsync(
        HostServiceAuditEvent item, CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(item);
        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            INSERT INTO socksdeck_host_service_audit (
                event_id, occurred_at, actor_issuer, actor_subject,
                operation, service_name, reason, outcome, detail_code
            ) VALUES (
                @event_id, @occurred_at, @actor_issuer, @actor_subject,
                @operation, @service_name, @reason, @outcome, @detail_code
            );
            """;
        Add(command, "event_id", item.EventId);
        Add(command, "occurred_at", item.OccurredAt);
        Add(command, "actor_issuer", item.ActorIssuer);
        Add(command, "actor_subject", item.ActorSubject);
        Add(command, "operation", item.Operation);
        Add(command, "service_name", item.ServiceName);
        Add(command, "reason", item.Reason);
        Add(command, "outcome", item.Outcome);
        Add(command, "detail_code", (object?)item.DetailCode ?? DBNull.Value);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
