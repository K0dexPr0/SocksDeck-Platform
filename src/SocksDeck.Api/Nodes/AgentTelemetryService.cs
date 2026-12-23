using System.Data.Common;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Nodes;

public sealed record AgentTelemetryHeaders(
    string NodeId,
    string Timestamp,
    string Nonce,
    string Signature);

public sealed record AgentTelemetryMemory(long? TotalBytes, long? AvailableBytes, string Source);
public sealed record AgentTelemetryDisk(string MountPoint, string FileSystem, long TotalBytes, long AvailableBytes);
public sealed record AgentTelemetrySystemd(string Status, IReadOnlyList<string> RunningServices);
public sealed record AgentTelemetryPayload(
    DateTimeOffset CollectedAt,
    string Hostname,
    string OperatingSystem,
    string? Distribution,
    string? DistributionVersion,
    string Architecture,
    int LogicalProcessorCount,
    AgentTelemetryMemory? Memory,
    IReadOnlyList<AgentTelemetryDisk>? Disks,
    int NetworkInterfaceCount,
    AgentTelemetrySystemd? Systemd);

/// <summary>
/// Verifies a body-bound P-256 agent signature and stores a bounded telemetry
/// snapshot through a narrowly scoped SECURITY DEFINER function.
/// </summary>
public sealed class AgentTelemetryService(ISocksDeckDbConnectionFactory connections)
{
    public const string TelemetryMethod = "POST";
    public const string TelemetryPath = "/api/v1/agent/telemetry";
    public const int MaximumClockSkewSeconds = 60;
    public const int MaximumPayloadBytes = 16 * 1024;
    private static readonly TimeSpan MaximumSnapshotAge = TimeSpan.FromMinutes(10);
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public async Task<bool> TryAcceptAsync(
        AgentTelemetryHeaders headers,
        ReadOnlyMemory<byte> payloadBytes,
        CancellationToken cancellationToken = default)
    {
        if (payloadBytes.IsEmpty || payloadBytes.Length > MaximumPayloadBytes ||
            !TryValidatePayload(payloadBytes, out _))
            return false;

        if (!Guid.TryParseExact(headers.NodeId, "D", out var nodeId) || nodeId == Guid.Empty ||
            !long.TryParse(headers.Timestamp, NumberStyles.None, CultureInfo.InvariantCulture, out var timestamp) ||
            !IsFresh(timestamp) ||
            !TryDecodeBase64Url(headers.Nonce, 16, 32, out var nonceBytes) ||
            !TryDecodeBase64Url(headers.Signature, 8, 80, out var signatureBytes))
            return false;

        await using var connection = await connections.OpenConnectionAsync(cancellationToken);
        byte[] publicKeySpki;
        string status;
        await using (var identityCommand = connection.CreateCommand())
        {
            identityCommand.CommandText =
                "SELECT public_key_spki, node_status FROM socksdeck_get_agent_identity(@node_id);";
            Add(identityCommand, "node_id", nodeId);
            await using var reader = await identityCommand.ExecuteReaderAsync(cancellationToken);
            if (!await reader.ReadAsync(cancellationToken))
                return false;
            publicKeySpki = reader.GetFieldValue<byte[]>(0);
            status = reader.GetString(1);
        }

        if (status is not ("pending" or "online" or "offline"))
            return false;

        var bodyHash = EncodeBase64Url(SHA256.HashData(payloadBytes.Span));
        var canonical = CreateCanonicalMessage(nodeId, timestamp, headers.Nonce, bodyHash);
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
        await using var telemetryCommand = connection.CreateCommand();
        telemetryCommand.CommandText =
            "SELECT socksdeck_record_agent_telemetry(@node_id, @nonce_sha256, @telemetry::jsonb);";
        Add(telemetryCommand, "node_id", nodeId);
        Add(telemetryCommand, "nonce_sha256", nonceHash);
        Add(telemetryCommand, "telemetry", Encoding.UTF8.GetString(payloadBytes.Span));
        return (bool)(await telemetryCommand.ExecuteScalarAsync(cancellationToken) ?? false);
    }

    public static string CreateCanonicalMessage(
        Guid nodeId, long timestamp, string nonce, string bodyHash) =>
        $"SocksDeck-Agent-v2\n{nodeId:D}\n{TelemetryMethod}\n{TelemetryPath}\n" +
        $"{timestamp.ToString(CultureInfo.InvariantCulture)}\n{nonce}\n{bodyHash}\n";

    private static bool TryValidatePayload(
        ReadOnlyMemory<byte> payloadBytes, out AgentTelemetryPayload? payload)
    {
        payload = null;
        try
        {
            payload = JsonSerializer.Deserialize<AgentTelemetryPayload>(payloadBytes.Span, JsonOptions);
        }
        catch (JsonException)
        {
            return false;
        }

        if (payload is null ||
            payload.CollectedAt < DateTimeOffset.UtcNow - MaximumSnapshotAge ||
            payload.CollectedAt > DateTimeOffset.UtcNow.AddSeconds(60) ||
            !IsBoundedText(payload.Hostname, 128) ||
            !IsBoundedText(payload.OperatingSystem, 256) ||
            !IsOptionalBoundedText(payload.Distribution, 128) ||
            !IsOptionalBoundedText(payload.DistributionVersion, 64) ||
            payload.Architecture is not ("x64" or "arm64" or "x86" or "unknown") ||
            payload.LogicalProcessorCount is < 1 or > 4096 ||
            payload.NetworkInterfaceCount is < 0 or > 256 ||
            payload.Memory is null || !IsBoundedText(payload.Memory.Source, 64) ||
            payload.Disks is null || payload.Disks.Count > 16 ||
            payload.Systemd is null ||
            payload.Systemd.Status is not ("available" or "not-detected" or "not-applicable" or "unavailable" or "timeout") ||
            payload.Systemd.RunningServices is null || payload.Systemd.RunningServices.Count > 100)
            return false;

        var memory = payload.Memory;
        if (memory.TotalBytes.HasValue != memory.AvailableBytes.HasValue ||
            (memory.TotalBytes.HasValue &&
                (memory.TotalBytes.Value <= 0 || memory.AvailableBytes!.Value < 0 ||
                 memory.AvailableBytes.Value > memory.TotalBytes.Value)))
            return false;

        foreach (var disk in payload.Disks)
        {
            if (disk is null || !IsBoundedText(disk.MountPoint, 256) ||
                !IsBoundedText(disk.FileSystem, 64) ||
                disk.TotalBytes <= 0 || disk.AvailableBytes < 0 ||
                disk.AvailableBytes > disk.TotalBytes)
                return false;
        }

        foreach (var service in payload.Systemd.RunningServices)
        {
            if (!IsBoundedText(service, 128) ||
                !service.EndsWith(".service", StringComparison.Ordinal) ||
                service.Any(char.IsControl))
                return false;
        }

        return true;
    }

    private static bool IsBoundedText(string? value, int maxLength) =>
        !string.IsNullOrWhiteSpace(value) && value.Length <= maxLength &&
        !value.Any(char.IsControl);

    private static bool IsOptionalBoundedText(string? value, int maxLength) =>
        value is null || (value.Length <= maxLength && !value.Any(char.IsControl));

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
            var canonical = EncodeBase64Url(decoded);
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
