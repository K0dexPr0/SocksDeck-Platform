using System.Security.Cryptography;
using System.Text;
using SocksDeck.Api.Nodes;

namespace SocksDeck.Api.Tests;

internal static class AgentHeartbeatServiceTests
{
    public static void Run()
    {
        using var key = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var nodeId = Guid.NewGuid();
        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var nonceBytes = RandomNumberGenerator.GetBytes(24);
        var nonce = Convert.ToBase64String(nonceBytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var canonical = AgentHeartbeatService.CreateCanonicalMessage(nodeId, timestamp, nonce);
        var signature = key.SignData(Encoding.UTF8.GetBytes(canonical), HashAlgorithmName.SHA256,
            DSASignatureFormat.Rfc3279DerSequence);

        using var verifier = ECDsa.Create();
        verifier.ImportSubjectPublicKeyInfo(key.ExportSubjectPublicKeyInfo(), out _);
        Check(verifier.VerifyData(Encoding.UTF8.GetBytes(canonical), signature,
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
            "P-256 agent signature verifies against the registered public key");

        var changedNode = AgentHeartbeatService.CreateCanonicalMessage(Guid.NewGuid(), timestamp, nonce);
        Check(!verifier.VerifyData(Encoding.UTF8.GetBytes(changedNode), signature,
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
            "signature is bound to the exact node identity");
        var changedPath = canonical.Replace(AgentHeartbeatService.HeartbeatPath, "/api/v1/agent/commands", StringComparison.Ordinal);
        Check(!verifier.VerifyData(Encoding.UTF8.GetBytes(changedPath), signature,
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
            "signature is bound to the exact endpoint and cannot be replayed on another route");

        var signatureText = Convert.ToBase64String(signature).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        Check(signatureText.Length is >= 80 and <= 110, "DER signature header representation is bounded");
        Check(nonce.Length is >= 22 and <= 43, "nonce has at least 128 bits of entropy");
        Check(AgentHeartbeatService.CreateCanonicalMessage(nodeId, timestamp, nonce).EndsWith("\n", StringComparison.Ordinal),
            "canonical request includes its final newline");
        Console.WriteLine("Agent heartbeat signature tests passed (P-256 canonical request binding).");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"Agent heartbeat test failed: {description}.");
    }
}
