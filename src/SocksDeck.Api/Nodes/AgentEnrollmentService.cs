using System.Data.Common;
using System.Security.Cryptography;
using Npgsql;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Nodes;

public sealed record AgentEnrollmentRequest(
    string Token,
    string NodeName,
    string Platform,
    string Architecture,
    string AgentVersion,
    string PublicKeySpki);

public sealed record AgentEnrollmentResult(Guid NodeId);

public sealed class AgentEnrollmentConflictException(string message) : Exception(message);

/// <summary>
/// Consumes an enrollment token through a narrowly scoped SECURITY DEFINER database
/// function. The API runtime role never receives cross-tenant RLS bypass privileges.
/// </summary>
public sealed class AgentEnrollmentService(ISocksDeckDbConnectionFactory connections)
{
    public async Task<AgentEnrollmentResult?> EnrollAsync(
        byte[] tokenHash,
        string nodeName,
        string platform,
        string architecture,
        string agentVersion,
        byte[] publicKeySpki,
        string keyFingerprint,
        CancellationToken cancellationToken = default)
    {
        if (tokenHash is null || tokenHash.Length != 32)
            throw new ArgumentException("Enrollment token hash must be exactly 32 bytes.", nameof(tokenHash));
        if (publicKeySpki is null || publicKeySpki.Length is < 64 or > 512)
            throw new ArgumentException("Agent public key SPKI length is invalid.", nameof(publicKeySpki));
        try
        {
            using var ecdsa = ECDsa.Create();
            ecdsa.ImportSubjectPublicKeyInfo(publicKeySpki, out var bytesRead);
            if (bytesRead != publicKeySpki.Length || ecdsa.KeySize != 256 ||
                ecdsa.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
                throw new ArgumentException("Agent public key must be a canonical P-256 SPKI.", nameof(publicKeySpki));
        }
        catch (CryptographicException exception)
        {
            throw new ArgumentException("Agent public key is not a valid ECDSA SPKI.", nameof(publicKeySpki), exception);
        }
        var computedFingerprint = Convert.ToHexString(SHA256.HashData(publicKeySpki)).ToLowerInvariant();
        if (!string.Equals(computedFingerprint, keyFingerprint, StringComparison.Ordinal))
            throw new ArgumentException("Agent public-key fingerprint does not match the SPKI bytes.", nameof(keyFingerprint));

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT node_id
              FROM socksdeck_enroll_agent_node(
                  @token_hash, @node_name, @platform, @architecture,
                  @agent_version, @public_key_spki, @key_fingerprint
              );
            """;
        Add(command, "token_hash", tokenHash);
        Add(command, "node_name", nodeName);
        Add(command, "platform", platform);
        Add(command, "architecture", architecture);
        Add(command, "agent_version", agentVersion);
        Add(command, "public_key_spki", publicKeySpki);
        Add(command, "key_fingerprint", keyFingerprint);

        try
        {
            var result = await command.ExecuteScalarAsync(cancellationToken);
            return result is Guid nodeId ? new AgentEnrollmentResult(nodeId) : null;
        }
        catch (PostgresException exception) when (
            exception.SqlState == PostgresErrorCodes.UniqueViolation &&
            exception.ConstraintName is "socksdeck_nodes_tenant_id_node_name_key"
                or "ux_socksdeck_nodes_agent_key_fingerprint")
        {
            throw new AgentEnrollmentConflictException("Node name or agent key is already registered.");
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
