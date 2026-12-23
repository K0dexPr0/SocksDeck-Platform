using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace SocksDeck.Agent.Protocol;

public sealed record SignedHeartbeat(string Timestamp, string Nonce, string Signature);
public sealed record SignedAgentRequest(string Timestamp, string Nonce, string Signature);

public static class AgentRequestSigner
{
    public const string HeartbeatMethod = "POST";
    public const string HeartbeatPath = "/api/v1/agent/heartbeat";
    public const string TelemetryMethod = "POST";
    public const string TelemetryPath = "/api/v1/agent/telemetry";
    public const string CommandPollMethod = "GET";
    public const string CommandPollPath = "/api/v1/agent/commands/next";
    public const string CommandResultMethod = "POST";
    public const string CommandResultPath = "/api/v1/agent/commands/result";

    public static SignedHeartbeat CreateHeartbeat(ECDsa privateKey, Guid nodeId)
    {
        ValidateKey(privateKey, nodeId);
        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var nonceBytes = RandomNumberGenerator.GetBytes(24);
        var nonce = EncodeBase64Url(nonceBytes);
        var canonical = CreateCanonicalMessage(nodeId, timestamp, nonce);
        var signatureBytes = Sign(privateKey, canonical);
        try
        {
            return new SignedHeartbeat(timestamp.ToString(CultureInfo.InvariantCulture), nonce, EncodeBase64Url(signatureBytes));
        }
        finally
        {
            CryptographicOperations.ZeroMemory(nonceBytes);
            CryptographicOperations.ZeroMemory(signatureBytes);
        }
    }

    public static string CreateCanonicalMessage(Guid nodeId, long timestamp, string nonce) =>
        $"SocksDeck-Agent-v1\n{nodeId:D}\n{HeartbeatMethod}\n{HeartbeatPath}\n{timestamp.ToString(CultureInfo.InvariantCulture)}\n{nonce}\n";

    public static SignedAgentRequest CreateTelemetry(ECDsa privateKey, Guid nodeId, ReadOnlySpan<byte> payload)
    {
        ValidateKey(privateKey, nodeId);
        if (payload.IsEmpty || payload.Length > 16 * 1024)
            throw new ArgumentException("Telemetry payload size is outside the allowed range.", nameof(payload));
        return CreateSignedRequest(privateKey, nodeId, TelemetryMethod, TelemetryPath, payload);
    }

    public static SignedAgentRequest CreateCommandPoll(ECDsa privateKey, Guid nodeId) =>
        CreateSignedRequest(privateKey, nodeId, CommandPollMethod, CommandPollPath, ReadOnlySpan<byte>.Empty);

    public static SignedAgentRequest CreateCommandResult(ECDsa privateKey, Guid nodeId, ReadOnlySpan<byte> payload)
    {
        if (payload.IsEmpty || payload.Length > 8 * 1024)
            throw new ArgumentException("Command result payload size is outside the allowed range.", nameof(payload));
        return CreateSignedRequest(privateKey, nodeId, CommandResultMethod, CommandResultPath, payload);
    }

    public static string CreateTelemetryCanonicalMessage(Guid nodeId, long timestamp, string nonce, string bodyHash) =>
        CreateV2CanonicalMessage(nodeId, timestamp, TelemetryMethod, TelemetryPath, nonce, bodyHash);

    public static string CreateV2CanonicalMessage(
        Guid nodeId, long timestamp, string method, string path, string nonce, string bodyHash) =>
        $"SocksDeck-Agent-v2\n{nodeId:D}\n{method}\n{path}\n{timestamp.ToString(CultureInfo.InvariantCulture)}\n{nonce}\n{bodyHash}\n";

    public static string EncodeBase64Url(ReadOnlySpan<byte> bytes) =>
        Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');

    private static SignedAgentRequest CreateSignedRequest(
        ECDsa privateKey, Guid nodeId, string method, string path, ReadOnlySpan<byte> payload)
    {
        ValidateKey(privateKey, nodeId);
        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var nonceBytes = RandomNumberGenerator.GetBytes(24);
        var nonce = EncodeBase64Url(nonceBytes);
        var bodyHash = EncodeBase64Url(SHA256.HashData(payload));
        var canonical = CreateV2CanonicalMessage(nodeId, timestamp, method, path, nonce, bodyHash);
        var signatureBytes = Sign(privateKey, canonical);
        try
        {
            return new SignedAgentRequest(timestamp.ToString(CultureInfo.InvariantCulture), nonce, EncodeBase64Url(signatureBytes));
        }
        finally
        {
            CryptographicOperations.ZeroMemory(nonceBytes);
            CryptographicOperations.ZeroMemory(signatureBytes);
        }
    }

    private static byte[] Sign(ECDsa privateKey, string canonical) =>
        privateKey.SignData(Encoding.UTF8.GetBytes(canonical), HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);

    private static void ValidateKey(ECDsa privateKey, Guid nodeId)
    {
        ArgumentNullException.ThrowIfNull(privateKey);
        if (nodeId == Guid.Empty)
            throw new ArgumentException("A valid registered node ID is required.", nameof(nodeId));
        if (privateKey.KeySize != 256 || privateKey.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
            throw new CryptographicException("The agent signing key must be ECDSA P-256.");
    }
}
