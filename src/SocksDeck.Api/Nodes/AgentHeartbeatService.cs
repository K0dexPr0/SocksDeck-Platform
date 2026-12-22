using System.Data.Common;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Nodes;

public sealed record AgentHeartbeatHeaders(
    string NodeId,
    string Timestamp,
    string Nonce,
    string Signature);

/// <summary>
/// Verifies a P-256 signed, bodyless heartbeat and atomically records its nonce.
/// The registered node public key is the sole agent identity; no tenant or role
/// supplied by the agent is trusted.
/// </summary>
public sealed class AgentHeartbeatService(ISocksDeckDbConnectionFactory connections)
{
    public const string HeartbeatMethod = "POST";
    public const string HeartbeatPath = "/api/v1/agent/heartbeat";
    public const int MaximumClockSkewSeconds = 60;

    public async Task<bool> TryAcceptAsync(
        AgentHeartbeatHeaders headers,
        CancellationToken cancellationToken = default)
    {
        if (!Guid.TryParseExact(headers.NodeId, "D", out var nodeId) || nodeId == Guid.Empty ||
            !long.TryParse(headers.Timestamp, NumberStyles.None, CultureInfo.InvariantCulture, out var timestamp) ||
            !IsFresh(timestamp) ||
            !TryDecodeBase64Url(headers.Nonce, 16, 32, out var nonceBytes) ||
            !TryDecodeBase64Url(headers.Signature, 64, 80, out var signatureBytes))
            return false;

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        byte[] publicKeySpki;
        string status;
        await using (var identityCommand = connection.CreateCommand())
        {
            identityCommand.CommandText = "SELECT public_key_spki, node_status FROM socksdeck_get_agent_identity(@node_id);";
            Add(identityCommand, "node_id", nodeId);
            await using var reader = await identityCommand.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                return false;
            publicKeySpki = reader.GetFieldValue<byte[]>(0);
            status = reader.GetString(1);
        }

        if (status is not ("pending" or "online" or "offline"))
            return false;

        var canonical = CreateCanonicalMessage(nodeId, timestamp, headers.Nonce);
        try
        {
            using var ecdsa = ECDsa.Create();
            ecdsa.ImportSubjectPublicKeyInfo(publicKeySpki, out var bytesRead);
            if (bytesRead != publicKeySpki.Length || ecdsa.KeySize != 256 ||
                ecdsa.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7" ||
                !ecdsa.VerifyData(Encoding.UTF8.GetBytes(canonical), signatureBytes,
                    HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence))
                return false;
        }
        catch (CryptographicException)
        {
            return false;
        }

        var nonceHash = SHA256.HashData(nonceBytes);
        await using var heartbeatCommand = connection.CreateCommand();
        heartbeatCommand.CommandText = "SELECT socksdeck_record_agent_heartbeat(@node_id, @nonce_sha256);";
        Add(heartbeatCommand, "node_id", nodeId);
        Add(heartbeatCommand, "nonce_sha256", nonceHash);
        return (bool)(await heartbeatCommand.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public static string CreateCanonicalMessage(Guid nodeId, long timestamp, string nonce) =>
        $"SocksDeck-Agent-v1\n{nodeId:D}\n{HeartbeatMethod}\n{HeartbeatPath}\n{timestamp.ToString(CultureInfo.InvariantCulture)}\n{nonce}\n";

    private static bool IsFresh(long timestamp)
    {
        var now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        return timestamp >= now - MaximumClockSkewSeconds &&
               timestamp <= now + MaximumClockSkewSeconds;
    }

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
            if (decoded.Length < minBytes || decoded.Length > maxBytes)
                return false;
            var canonical = Convert.ToBase64String(decoded).TrimEnd('=').Replace('+', '-').Replace('/', '_');
            if (!string.Equals(canonical, value, StringComparison.Ordinal))
                return false;
            bytes = decoded;
            return true;
        }
        catch (FormatException)
        {
            return false;
        }
    }

    private static void Add(DbCommand command, string name, object value)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.Value = value;
        command.Parameters.Add(parameter);
    }
}
