using System.Text.Json;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.Nodes;

public sealed record NodeSummary(
    Guid NodeId,
    string NodeName,
    string Platform,
    string Architecture,
    string Status,
    string? AgentVersion,
    DateTimeOffset? LastSeenAt,
    DateTimeOffset CreatedAt,
    JsonElement? TelemetrySnapshot,
    DateTimeOffset? TelemetryCollectedAt);

/// <summary>
/// Reads nodes only through the active tenant transaction. The store accepts no
/// tenant ID parameter; PostgreSQL RLS derives scope from the transaction-local context.
/// </summary>
public sealed class PostgresNodeInventoryStore
{
    public async Task<IReadOnlyList<NodeSummary>> ListAsync(
        TenantDatabaseSession session, CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(session);
        await using var command = session.Connection.CreateCommand();
        command.Transaction = session.Transaction;
        command.CommandText = """
            SELECT node_id, node_name, platform, architecture, status,
                   agent_version, last_seen_at, created_at,
                   telemetry_snapshot::text, telemetry_collected_at
              FROM socksdeck_nodes
             ORDER BY created_at DESC, node_id;
            """;

        var nodes = new List<NodeSummary>();
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        while (await reader.ReadAsync(cancellationToken))
        {
            nodes.Add(new NodeSummary(
                reader.GetGuid(0),
                reader.GetString(1),
                reader.GetString(2),
                reader.GetString(3),
                reader.GetString(4),
                reader.IsDBNull(5) ? null : reader.GetString(5),
                reader.IsDBNull(6) ? null : reader.GetFieldValue<DateTimeOffset>(6),
                reader.GetFieldValue<DateTimeOffset>(7),
                ReadTelemetry(reader),
                reader.IsDBNull(9) ? null : reader.GetFieldValue<DateTimeOffset>(9)));
        }

        return nodes;
    }

    private static JsonElement? ReadTelemetry(System.Data.Common.DbDataReader reader)
    {
        if (reader.IsDBNull(8)) return null;
        using var document = JsonDocument.Parse(reader.GetString(8));
        return document.RootElement.Clone();
    }
}
