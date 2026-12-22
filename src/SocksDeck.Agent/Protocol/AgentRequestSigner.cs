using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace SocksDeck.Agent.Protocol;

public sealed record SignedHeartbeat(
    string Timestamp,
    string Nonce,
    string Signature);

public sealed record SignedAgentRequest(
    string Timestamp,
    string Nonce,
    string Signature);

public static class AgentRequestSigner
{
    public const string HeartbeatMethod = "POST";
    public const string HeartbeatPath = "/api/v1/agent/heartbeat";
    public const string TelemetryMethod = "POST";
    public const string TelemetryPath = "/api/v1/agent/telemetry";

    public static SignedHeartbeat CreateHeartbeat(ECDsa privateKey, Guid nodeId)
    {
        ArgumentNullException.ThrowIfNull(privateKey);
        if (nodeId == Guid.Empty)
            throw new ArgumentException("A valid registered node ID is required.", nameof(nodeId));
        if (privateKey.KeySize != 256 ||
            privateKey.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
            throw new CryptographicException("The agent signing key must be ECDSA P-256.");

        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var nonceBytes = RandomNumberGenerator.GetBytes(24);
        var nonce = EncodeBase64Url(nonceBytes);
        var canonical = CreateCanonicalMessage(nodeId, timestamp, nonce);
        var signatureBytes = privateKey.SignData(
            Encoding.UTF8.GetBytes(canonical),
            HashAlgorithmName.SHA256,
            DSASignatureFormat.Rfc3279DerSequence);
        try
        {
            return new SignedHeartbeat(
                timestamp.ToString(CultureInfo.InvariantCulture),
                nonce,
                EncodeBase64Url(signatureBytes));
        }
        finally
        {
            CryptographicOperations.ZeroMemory(nonceBytes);
            CryptographicOperations.ZeroMemory(signatureBytes);
        }
    }

    public static string CreateCanonicalMessage(Guid nodeId, long timestamp, string nonce) =>
        $"SocksDeck-Agent-v1\n{nodeId:D}\n{HeartbeatMethod}\n{HeartbeatPath}\n" +
        $"{timestamp.ToString(CultureInfo.InvariantCulture)}\n{nonce}\n";


    public static SignedAgentRequest CreateTelemetry(
        ECDsa privateKey, Guid nodeId, ReadOnlySpan<byte> payload)
    {
        ArgumentNullException.ThrowIfNull(privateKey);
        if (nodeId == Guid.Empty)
            throw new ArgumentException("A valid registered node ID is required.", nameof(nodeId));
        if (privateKey.KeySize != 256 ||
            privateKey.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
            throw new CryptographicException("The agent signing key must be ECDSA P-256.");
        if (payload.IsEmpty || payload.Length > 16 * 1024)
            throw new ArgumentException("Telemetry payload size is outside the allowed range.", nameof(payload));

        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var nonceBytes = RandomNumberGenerator.GetBytes(24);
        var nonce = EncodeBase64Url(nonceBytes);
        var bodyHash = EncodeBase64Url(SHA256.HashData(payload));
        var canonical = CreateTelemetryCanonicalMessage(nodeId, timestamp, nonce, bodyHash);
        var signatureBytes = privateKey.SignData(
            Encoding.UTF8.GetBytes(canonical),
            HashAlgorithmName.SHA256,
            DSASignatureFormat.Rfc3279DerSequence);
        try
        {
            return new SignedAgentRequest(
                timestamp.ToString(CultureInfo.InvariantCulture),
                nonce,
                EncodeBase64Url(signatureBytes));
        }
        finally
        {
            CryptographicOperations.ZeroMemory(nonceBytes);
            CryptographicOperations.ZeroMemory(signatureBytes);
        }
    }

    public static string CreateTelemetryCanonicalMessage(
        Guid nodeId, long timestamp, string nonce, string bodyHash) =>
        $"SocksDeck-Agent-v2\n{nodeId:D}\n{TelemetryMethod}\n{TelemetryPath}\n" +
        $"{timestamp.ToString(CultureInfo.InvariantCulture)}\n{nonce}\n{bodyHash}\n";

    public static string EncodeBase64Url(ReadOnlySpan<byte> bytes) =>
        Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
}
