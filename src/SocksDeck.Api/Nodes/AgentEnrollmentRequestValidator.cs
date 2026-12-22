using System.Security.Cryptography;

namespace SocksDeck.Api.Nodes;

/// <summary>Strict validation for unauthenticated agent enrollment input.</summary>
public static class AgentEnrollmentRequestValidator
{
    public static bool TryValidate(
        AgentEnrollmentRequest? request,
        out byte[] tokenBytes,
        out byte[] publicKeySpki,
        out string keyFingerprint)
    {
        tokenBytes = [];
        publicKeySpki = [];
        keyFingerprint = string.Empty;

        if (request is null ||
            !TryDecodeEnrollmentToken(request.Token, out tokenBytes) ||
            !IsValidNodeName(request.NodeName) ||
            request.Platform is not ("linux" or "windows") ||
            request.Architecture is not ("x64" or "arm64" or "unknown") ||
            string.IsNullOrWhiteSpace(request.AgentVersion) ||
            request.AgentVersion.Length > 64 ||
            request.AgentVersion.Any(char.IsControl) ||
            !TryImportP256PublicKey(request.PublicKeySpki, out publicKeySpki))
        {
            tokenBytes = [];
            publicKeySpki = [];
            return false;
        }

        keyFingerprint = Convert.ToHexString(SHA256.HashData(publicKeySpki)).ToLowerInvariant();
        return true;
    }

    private static bool TryDecodeEnrollmentToken(string token, out byte[] tokenBytes)
    {
        tokenBytes = [];
        if (string.IsNullOrWhiteSpace(token) || token.Length != 43 ||
            token.Any(character => !char.IsAsciiLetterOrDigit(character) && character is not '-' and not '_'))
            return false;

        var base64 = token.Replace('-', '+').Replace('_', '/');
        base64 += new string('=', (4 - base64.Length % 4) % 4);
        try
        {
            tokenBytes = Convert.FromBase64String(base64);
            if (tokenBytes.Length != 32)
            {
                tokenBytes = [];
                return false;
            }

            var canonical = Convert.ToBase64String(tokenBytes)
                .TrimEnd('=').Replace('+', '-').Replace('/', '_');
            if (!string.Equals(canonical, token, StringComparison.Ordinal))
            {
                tokenBytes = [];
                return false;
            }
            return true;
        }
        catch (FormatException)
        {
            tokenBytes = [];
            return false;
        }
    }

    private static bool IsValidNodeName(string nodeName) =>
        !string.IsNullOrWhiteSpace(nodeName) &&
        nodeName.Length <= 128 &&
        char.IsAsciiLetterOrDigit(nodeName[0]) &&
        nodeName.All(character =>
            char.IsAsciiLetterOrDigit(character) || character is '-' or '_' or '.');

    private static bool TryImportP256PublicKey(string encodedKey, out byte[] publicKeySpki)
    {
        publicKeySpki = [];
        if (string.IsNullOrWhiteSpace(encodedKey) || encodedKey.Length > 2048)
            return false;

        try
        {
            var candidate = Convert.FromBase64String(encodedKey);
            if (candidate.Length is < 64 or > 512)
                return false;

            using var ecdsa = ECDsa.Create();
            ecdsa.ImportSubjectPublicKeyInfo(candidate, out var bytesRead);
            var curveOid = ecdsa.ExportParameters(false).Curve.Oid.Value;
            if (bytesRead != candidate.Length || ecdsa.KeySize != 256 ||
                curveOid != "1.2.840.10045.3.1.7")
                return false;

            publicKeySpki = candidate;
            return true;
        }
        catch (FormatException)
        {
            return false;
        }
        catch (CryptographicException)
        {
            return false;
        }
    }
}
