using System.Security.Cryptography;
using System.Text;
using SocksDeck.Api.Nodes;

namespace SocksDeck.Api.Tests;

internal static class AgentCommandServiceTests
{
    public static void Run()
    {
        using var key = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var nodeId = Guid.NewGuid();
        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var nonceBytes = RandomNumberGenerator.GetBytes(24);
        var nonce = Convert.ToBase64String(nonceBytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var body = Encoding.UTF8.GetBytes("{\"commandId\":\"00000000-0000-0000-0000-000000000001\"}");
        var bodyHash = Convert.ToBase64String(SHA256.HashData(body)).TrimEnd('=').Replace('+', '-').Replace('/', '_');

        var pollCanonical = AgentCommandService.CreateCanonicalMessage(
            nodeId, timestamp, AgentCommandService.PollMethod, AgentCommandService.PollPath,
            nonce, Convert.ToBase64String(SHA256.HashData(Array.Empty<byte>())).TrimEnd('=').Replace('+', '-').Replace('/', '_'));
        var resultCanonical = AgentCommandService.CreateCanonicalMessage(
            nodeId, timestamp, AgentCommandService.ResultMethod, AgentCommandService.ResultPath, nonce, bodyHash);
        var signature = key.SignData(Encoding.UTF8.GetBytes(resultCanonical),
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence);

        using var verifier = ECDsa.Create();
        verifier.ImportSubjectPublicKeyInfo(key.ExportSubjectPublicKeyInfo(), out _);
        Check(verifier.VerifyData(Encoding.UTF8.GetBytes(resultCanonical), signature,
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
            "signed result request verifies with enrolled P-256 public key");
        Check(!verifier.VerifyData(Encoding.UTF8.GetBytes(pollCanonical), signature,
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
            "result signature cannot be replayed as a poll request");

        var changedBody = AgentCommandService.CreateCanonicalMessage(
            nodeId, timestamp, AgentCommandService.ResultMethod, AgentCommandService.ResultPath,
            nonce, Convert.ToBase64String(SHA256.HashData(Encoding.UTF8.GetBytes("{}")))
                .TrimEnd('=').Replace('+', '-').Replace('/', '_'));
        Check(!verifier.VerifyData(Encoding.UTF8.GetBytes(changedBody), signature,
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
            "result signature is bound to the exact body hash");

        var changedNode = AgentCommandService.CreateCanonicalMessage(
            Guid.NewGuid(), timestamp, AgentCommandService.ResultMethod, AgentCommandService.ResultPath,
            nonce, bodyHash);
        Check(!verifier.VerifyData(Encoding.UTF8.GetBytes(changedNode), signature,
            HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
            "result signature is bound to the exact node ID");

        Check(nonce.Length is >= 22 and <= 43, "nonce carries at least 128 bits of entropy");
        Check(bodyHash.Length == 43, "SHA-256 body hash uses canonical base64url encoding");
        Console.WriteLine("Agent command signature contract tests passed.");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException($"Agent command service test failed: {description}.");
    }
}
