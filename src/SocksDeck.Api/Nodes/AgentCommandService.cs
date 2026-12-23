using System.Data.Common;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Nodes;

public sealed record AgentCommandHeaders(string NodeId, string Timestamp, string Nonce, string Signature);
public sealed record AgentCommandResultRequest(
    Guid CommandId,
    string PayloadSha256,
    string Status,
    string ResultCode,
    JsonElement Result);

public enum AgentCommandResultOutcome
{
    InvalidRequest,
    Accepted,
    Conflict
}

public sealed record AgentCommandEnvelope(
    Guid CommandId,
    long SequenceNumber,
    string Operation,
    JsonElement Arguments,
    string PayloadSha256,
    DateTimeOffset ExpiresAt);

/// <summary>
/// Authenticates node-bound command polling and result reports using the enrolled
/// P-256 key. The agent never supplies a tenant identifier or executable string.
/// </summary>
public sealed class AgentCommandService(ISocksDeckDbConnectionFactory connections)
{
    public const string PollMethod = "GET";
    public const string PollPath = "/api/v1/agent/commands/next";
    public const string ResultMethod = "POST";
    public const string ResultPath = "/api/v1/agent/commands/result";
    public const int MaximumResultBytes = 8 * 1024;
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        UnmappedMemberHandling = System.Text.Json.Serialization.JsonUnmappedMemberHandling.Disallow
    };

    public async Task<AgentCommandEnvelope?> TryClaimAsync(
        AgentCommandHeaders headers, CancellationToken cancellationToken = default)
    {
        if (!TryParseHeaders(headers, out var nodeId, out var timestamp, out var nonceBytes, out var signatureBytes))
            return null;

        var bodyHash = EncodeBase64Url(SHA256.HashData(Array.Empty<byte>()));
        if (!await VerifyNodeSignatureAsync(nodeId, timestamp, headers.Nonce, bodyHash,
                PollMethod, PollPath, signatureBytes, cancellationToken))
            return null;

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT command_id, sequence_number, operation, arguments::text,
                   payload_sha256, expires_at
              FROM socksdeck_claim_agent_command(@node_id, @nonce_sha256);
            """;
        Add(command, "node_id", nodeId);
        Add(command, "nonce_sha256", SHA256.HashData(nonceBytes));
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return null;

        using var arguments = JsonDocument.Parse(reader.GetString(3));
        return new AgentCommandEnvelope(
            reader.GetGuid(0),
            reader.GetInt64(1),
            reader.GetString(2),
            arguments.RootElement.Clone(),
            EncodeBase64Url(reader.GetFieldValue<byte[]>(4)),
            reader.GetFieldValue<DateTimeOffset>(5));
    }

    public async Task<AgentCommandResultOutcome> TryRecordResultAsync(
        AgentCommandHeaders headers,
        ReadOnlyMemory<byte> payload,
        CancellationToken cancellationToken = default)
    {
        if (payload.IsEmpty || payload.Length > MaximumResultBytes ||
            !TryParseHeaders(headers, out var nodeId, out var timestamp, out var nonceBytes, out var signatureBytes))
            return AgentCommandResultOutcome.InvalidRequest;

        AgentCommandResultRequest? result;
        try
        {
            result = JsonSerializer.Deserialize<AgentCommandResultRequest>(payload.Span, JsonOptions);
        }
        catch (JsonException)
        {
            return AgentCommandResultOutcome.InvalidRequest;
        }

        if (result is null || result.CommandId == Guid.Empty ||
            !TryDecodeBase64Url(result.PayloadSha256, 32, 32, out var commandHash) ||
            result.Status is not ("accepted" or "running" or "succeeded" or "failed" or "rejected") ||
            !IsSafeCode(result.ResultCode) ||
            result.Result.ValueKind != JsonValueKind.Object ||
            Encoding.UTF8.GetByteCount(result.Result.GetRawText()) > MaximumResultBytes ||
            !IsSafeResultObject(result.Result))
            return AgentCommandResultOutcome.InvalidRequest;

        var bodyHash = EncodeBase64Url(SHA256.HashData(payload.Span));
        if (!await VerifyNodeSignatureAsync(nodeId, timestamp, headers.Nonce, bodyHash,
                ResultMethod, ResultPath, signatureBytes, cancellationToken))
            return AgentCommandResultOutcome.InvalidRequest;

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT socksdeck_record_agent_command_result(
                @node_id, @nonce_sha256, @command_id, @payload_sha256,
                @status, @result_code, @result_json::jsonb);
            """;
        Add(command, "node_id", nodeId);
        Add(command, "nonce_sha256", SHA256.HashData(nonceBytes));
        Add(command, "command_id", result.CommandId);
        Add(command, "payload_sha256", commandHash);
        Add(command, "status", result.Status);
        Add(command, "result_code", result.ResultCode);
        Add(command, "result_json", result.Result.GetRawText());
        var accepted = (bool)(await command.ExecuteScalarAsync(cancellationToken) ?? false);
        return accepted ? AgentCommandResultOutcome.Accepted : AgentCommandResultOutcome.Conflict;
    }

    public static string CreateCanonicalMessage(
        Guid nodeId, long timestamp, string method, string path, string nonce, string bodyHash) =>
        $"SocksDeck-Agent-v2\n{nodeId:D}\n{method}\n{path}\n" +
        $"{timestamp.ToString(CultureInfo.InvariantCulture)}\n{nonce}\n{bodyHash}\n";

    private async Task<bool> VerifyNodeSignatureAsync(
        Guid nodeId, long timestamp, string nonce, string bodyHash,
        string method, string path, byte[] signature, CancellationToken cancellationToken)
    {
        var now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        if (timestamp < now - 60 || timestamp > now + 60)
            return false;

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = "SELECT public_key_spki, node_status FROM socksdeck_get_agent_identity(@node_id);";
        Add(command, "node_id", nodeId);
        await using var reader = await command.ExecuteReaderAsync(cancellationToken);
        if (!await reader.ReadAsync(cancellationToken))
            return false;
        var spki = reader.GetFieldValue<byte[]>(0);
        var status = reader.GetString(1);
        if (status is not ("pending" or "online" or "offline"))
            return false;

        try
        {
            using var key = ECDsa.Create();
            key.ImportSubjectPublicKeyInfo(spki, out var bytesRead);
            if (bytesRead != spki.Length || key.KeySize != 256 ||
                key.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
                return false;
            var canonical = CreateCanonicalMessage(nodeId, timestamp, method, path, nonce, bodyHash);
            return key.VerifyData(Encoding.UTF8.GetBytes(canonical), signature,
                HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);
        }
        catch (CryptographicException)
        {
            return false;
        }
    }

    private static bool TryParseHeaders(
        AgentCommandHeaders headers, out Guid nodeId, out long timestamp,
        out byte[] nonceBytes, out byte[] signatureBytes)
    {
        nodeId = Guid.Empty;
        timestamp = 0;
        nonceBytes = [];
        signatureBytes = [];
        return Guid.TryParseExact(headers.NodeId, "D", out nodeId) && nodeId != Guid.Empty &&
            long.TryParse(headers.Timestamp, NumberStyles.None, CultureInfo.InvariantCulture, out timestamp) &&
            TryDecodeBase64Url(headers.Nonce, 16, 32, out nonceBytes) &&
            TryDecodeBase64Url(headers.Signature, 8, 80, out signatureBytes);
    }

    private static bool IsSafeResultObject(JsonElement result)
    {
        string[] allowed = ["status", "services", "hostname", "operatingSystem",
            "architecture", "agentVersion", "capabilities", "uptimeSeconds", "errorCode"];
        foreach (var property in result.EnumerateObject())
        {
            if (!allowed.Contains(property.Name, StringComparer.Ordinal))
                return false;
            if (property.Name is "services" or "capabilities")
            {
                if (property.Value.ValueKind != JsonValueKind.Array || property.Value.GetArrayLength() > 100)
                    return false;
                foreach (var item in property.Value.EnumerateArray())
                    if (item.ValueKind != JsonValueKind.String || string.IsNullOrWhiteSpace(item.GetString()) ||
                        item.GetString()!.Length > 128 || item.GetString()!.Any(char.IsControl))
                        return false;
            }
            else if (property.Name == "uptimeSeconds")
            {
                if (property.Value.ValueKind != JsonValueKind.Number ||
                    !property.Value.TryGetInt64(out var uptime) || uptime < 0)
                    return false;
            }
            else if (property.Value.ValueKind != JsonValueKind.String ||
                     property.Value.GetString()!.Length > 256 ||
                     property.Value.GetString()!.Any(char.IsControl))
            {
                return false;
            }
        }
        return true;
    }

    private static bool IsSafeCode(string value) =>
        !string.IsNullOrWhiteSpace(value) && value.Length <= 64 &&
        value.All(character => char.IsAsciiLetterOrDigit(character) || character is '_' or '-');

    private static bool TryDecodeBase64Url(string value, int minBytes, int maxBytes, out byte[] bytes)
    {
        bytes = [];
        if (string.IsNullOrWhiteSpace(value) ||
            value.Any(character => !char.IsAsciiLetterOrDigit(character) && character is not '-' and not '_'))
            return false;
        try
        {
            var base64 = value.Replace('-', '+').Replace('_', '/');
            base64 += new string('=', (4 - base64.Length % 4) % 4);
            var decoded = Convert.FromBase64String(base64);
            if (decoded.Length < minBytes || decoded.Length > maxBytes ||
                !string.Equals(EncodeBase64Url(decoded), value, StringComparison.Ordinal))
                return false;
            bytes = decoded;
            return true;
        }
        catch (FormatException) { return false; }
    }

    private static string EncodeBase64Url(ReadOnlySpan<byte> bytes) =>
        Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
