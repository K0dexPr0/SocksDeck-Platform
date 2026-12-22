using System.Security.Cryptography;
using SocksDeck.Api.Nodes;

namespace SocksDeck.Api.Tests;

internal static class AgentEnrollmentRequestValidatorTests
{
    public static void Run()
    {
        var tokenBytes = RandomNumberGenerator.GetBytes(32);
        var token = Convert.ToBase64String(tokenBytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');

        using var p256 = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var p256Spki = p256.ExportSubjectPublicKeyInfo();
        var valid = new AgentEnrollmentRequest(
            token, "edge-01", "linux", "x64", "1.0.0", Convert.ToBase64String(p256Spki));

        Check(AgentEnrollmentRequestValidator.TryValidate(
            valid, out var decodedToken, out var decodedKey, out var fingerprint),
            "valid 256-bit enrollment token and P-256 SPKI are accepted");
        Check(decodedToken.SequenceEqual(tokenBytes), "Base64URL token decodes to the original 32 bytes");
        Check(decodedKey.SequenceEqual(p256Spki), "SPKI bytes are preserved exactly");
        Check(fingerprint == Convert.ToHexString(SHA256.HashData(p256Spki)).ToLowerInvariant(),
            "public-key fingerprint is SHA-256 of the exact SPKI bytes");

        using var p384 = ECDsa.Create(ECCurve.NamedCurves.nistP384);
        var p384Request = valid with { PublicKeySpki = Convert.ToBase64String(p384.ExportSubjectPublicKeyInfo()) };
        Check(!AgentEnrollmentRequestValidator.TryValidate(
            p384Request, out _, out _, out _), "non-P-256 curves are rejected");

        Check(!AgentEnrollmentRequestValidator.TryValidate(
            valid with { Token = "short" }, out _, out _, out _), "malformed enrollment tokens are rejected");
        const string base64UrlAlphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
        var lastCharacterIndex = base64UrlAlphabet.IndexOf(token[^1]);
        var nonCanonicalAlias = token[..^1] + base64UrlAlphabet[lastCharacterIndex ^ 1];
        Check(!AgentEnrollmentRequestValidator.TryValidate(
            valid with { Token = nonCanonicalAlias }, out _, out _, out _),
            "non-canonical Base64URL aliases are rejected");
        Check(!AgentEnrollmentRequestValidator.TryValidate(
            valid with { NodeName = "bad node name" }, out _, out _, out _), "invalid node names are rejected");
        Check(!AgentEnrollmentRequestValidator.TryValidate(
            valid with { Platform = "freebsd" }, out _, out _, out _), "unsupported operating systems are rejected");
        Check(!AgentEnrollmentRequestValidator.TryValidate(
            valid with { Architecture = "mips" }, out _, out _, out _), "unsupported architectures are rejected");
        Check(!AgentEnrollmentRequestValidator.TryValidate(
            valid with { AgentVersion = new string('v', 65) }, out _, out _, out _), "oversized agent versions are rejected");

        Console.WriteLine("Agent enrollment validation tests passed (Base64URL, P-256 SPKI, platform and metadata validation).");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"Agent enrollment validation test failed: {description}.");
    }
}
