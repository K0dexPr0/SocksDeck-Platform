using System.Security.Cryptography;
using System.Text.Json;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent.Runtime;

public sealed record PendingAgentCommandResult(
    Guid CommandId,
    string PayloadSha256,
    string ResultPayloadBase64,
    DateTimeOffset CreatedAt);

/// <summary>Durable, bounded outbox for command results not yet acknowledged by the control plane.</summary>
public sealed class AgentCommandJournal
{
    private const int MaximumPendingResults = 256;
    private readonly AgentKeyStore _keyStore;
    private readonly string _path;
    private readonly object _gate = new();
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public AgentCommandJournal(AgentKeyStore keyStore)
    {
        _keyStore = keyStore ?? throw new ArgumentNullException(nameof(keyStore));
        _path = Path.Combine(keyStore.RootPath, "command-outbox.json");
    }

    public IReadOnlyList<PendingAgentCommandResult> GetPending()
    {
        lock (_gate) return LoadUnsafe();
    }

    public PendingAgentCommandResult? Find(Guid commandId)
    {
        lock (_gate) return LoadUnsafe().FirstOrDefault(item => item.CommandId == commandId);
    }

    public void Store(PendingAgentCommandResult result)
    {
        ArgumentNullException.ThrowIfNull(result);
        if (result.CommandId == Guid.Empty || string.IsNullOrWhiteSpace(result.PayloadSha256) ||
            !IsCanonicalSha256(result.PayloadSha256) || string.IsNullOrWhiteSpace(result.ResultPayloadBase64) ||
            result.ResultPayloadBase64.Length > 12 * 1024)
            throw new ArgumentException("Command outbox entry is invalid.", nameof(result));
        lock (_gate)
        {
            var items = LoadUnsafe().Where(item => item.CommandId != result.CommandId).ToList();
            if (items.Count >= MaximumPendingResults)
                throw new InvalidOperationException("Agent command outbox is full; refusing to discard unacknowledged results.");
            items.Add(result);
            SaveUnsafe(items);
        }
    }

    public void Remove(Guid commandId)
    {
        lock (_gate)
        {
            var items = LoadUnsafe().Where(item => item.CommandId != commandId).ToList();
            SaveUnsafe(items);
        }
    }

    private List<PendingAgentCommandResult> LoadUnsafe()
    {
        if (!File.Exists(_path)) return [];
        var bytes = _keyStore.ReadSecureFile(_path);
        try
        {
            var items = JsonSerializer.Deserialize<List<PendingAgentCommandResult>>(bytes, JsonOptions)
                ?? throw new InvalidDataException("Agent command outbox is invalid.");
            if (items.Count > MaximumPendingResults ||
                items.Any(item => item.CommandId == Guid.Empty || string.IsNullOrWhiteSpace(item.PayloadSha256) ||
                    !IsCanonicalSha256(item.PayloadSha256) || string.IsNullOrWhiteSpace(item.ResultPayloadBase64) ||
                    item.ResultPayloadBase64.Length > 12 * 1024) ||
                items.Select(item => item.CommandId).Distinct().Count() != items.Count)
                throw new InvalidDataException("Agent command outbox failed integrity validation.");
            return items;
        }
        catch (JsonException exception)
        {
            throw new InvalidDataException("Agent command outbox JSON is invalid.", exception);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(bytes);
        }
    }

    private static bool IsCanonicalSha256(string value)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Length != 43 ||
            value.Any(character => !char.IsAsciiLetterOrDigit(character) && character is not '-' and not '_'))
            return false;
        try
        {
            var base64 = value.Replace('-', '+').Replace('_', '/') + "=";
            var bytes = Convert.FromBase64String(base64);
            return bytes.Length == 32 &&
                Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') == value;
        }
        catch (FormatException) { return false; }
    }

    private void SaveUnsafe(List<PendingAgentCommandResult> items)
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(items, JsonOptions);
        try { _keyStore.WriteSecureFile(_path, bytes, serviceWritable: true); }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }
}
