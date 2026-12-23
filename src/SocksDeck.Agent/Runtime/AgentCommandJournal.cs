using System.Security.Cryptography;
using System.Text.Json;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent.Runtime;

public sealed record PendingAgentCommandResult(
    Guid CommandId,
    string PayloadSha256,
    string ResultPayloadBase64,
    DateTimeOffset CreatedAt,
    bool IsDeadLetter = false,
    int? LastHttpStatus = null,
    DateTimeOffset? DeadLetteredAt = null,
    int DeliveryAttempts = 0,
    DateTimeOffset? NextAttemptAt = null);

/// <summary>Durable, bounded outbox and dead-letter journal for command results not yet acknowledged by the control plane.</summary>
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
        lock (_gate) return LoadUnsafe().Where(item => !item.IsDeadLetter).ToArray();
    }

    public PendingAgentCommandResult? GetNextDue(DateTimeOffset now)
    {
        lock (_gate)
            return LoadUnsafe().FirstOrDefault(item =>
                !item.IsDeadLetter && (item.NextAttemptAt is null || item.NextAttemptAt <= now));
    }

    public bool CanAcceptNewCommand
    {
        get
        {
            lock (_gate) return LoadUnsafe().Count < MaximumPendingResults;
        }
    }

    public PendingAgentCommandResult? Find(Guid commandId)
    {
        lock (_gate) return LoadUnsafe().FirstOrDefault(item => item.CommandId == commandId);
    }

    public void Store(PendingAgentCommandResult result)
    {
        ArgumentNullException.ThrowIfNull(result);
        if (!IsValidEntry(result))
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

    public void ScheduleRetry(Guid commandId, int? httpStatus, TimeSpan? retryAfter = null)
    {
        if (httpStatus is < 100 or > 599)
            throw new ArgumentOutOfRangeException(nameof(httpStatus));
        lock (_gate)
        {
            var items = LoadUnsafe();
            var index = items.FindIndex(item => item.CommandId == commandId && !item.IsDeadLetter);
            if (index < 0) return;
            var current = items[index];
            var attempts = Math.Min(31, current.DeliveryAttempts + 1);
            var backoffSeconds = Math.Min(300d, 15d * Math.Pow(2d, Math.Min(attempts - 1, 5)));
            var delay = retryAfter is { } requested && requested > TimeSpan.Zero
                ? (requested > TimeSpan.FromMinutes(5) ? TimeSpan.FromMinutes(5) : requested)
                : TimeSpan.FromSeconds(backoffSeconds);
            items[index] = current with
            {
                DeliveryAttempts = attempts,
                LastHttpStatus = httpStatus ?? current.LastHttpStatus,
                NextAttemptAt = DateTimeOffset.UtcNow.Add(delay)
            };
            SaveUnsafe(items);
        }
    }

    public void MarkDeadLetter(Guid commandId, int httpStatus)
    {
        if (httpStatus is < 100 or > 599)
            throw new ArgumentOutOfRangeException(nameof(httpStatus));
        lock (_gate)
        {
            var items = LoadUnsafe();
            var index = items.FindIndex(item => item.CommandId == commandId);
            if (index < 0) return;
            items[index] = items[index] with
            {
                IsDeadLetter = true,
                LastHttpStatus = httpStatus,
                DeadLetteredAt = DateTimeOffset.UtcNow
            };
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
                items.Any(item => !IsValidEntry(item)) ||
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

    private static bool IsValidEntry(PendingAgentCommandResult? item)
    {
        if (item is null || item.CommandId == Guid.Empty || item.CreatedAt == default ||
            (item.IsDeadLetter && (item.LastHttpStatus is < 100 or > 599 || item.DeadLetteredAt is null)) ||
            (!item.IsDeadLetter && item.DeadLetteredAt is not null) ||
            (item.LastHttpStatus is < 100 or > 599) || item.DeliveryAttempts is < 0 or > 31 ||
            !IsCanonicalSha256(item.PayloadSha256) ||
            string.IsNullOrWhiteSpace(item.ResultPayloadBase64) || item.ResultPayloadBase64.Length > 12 * 1024)
            return false;

        byte[]? payload = null;
        try
        {
            payload = Convert.FromBase64String(item.ResultPayloadBase64);
            if (payload.Length is 0 or > 8 * 1024 ||
                Convert.ToBase64String(payload) != item.ResultPayloadBase64)
                return false;

            using var document = JsonDocument.Parse(payload);
            var root = document.RootElement;
            return root.ValueKind == JsonValueKind.Object &&
                root.TryGetProperty("commandId", out var commandId) &&
                commandId.ValueKind == JsonValueKind.String &&
                Guid.TryParseExact(commandId.GetString(), "D", out var parsedId) &&
                parsedId == item.CommandId &&
                root.TryGetProperty("payloadSha256", out var payloadHash) &&
                payloadHash.ValueKind == JsonValueKind.String &&
                string.Equals(payloadHash.GetString(), item.PayloadSha256, StringComparison.Ordinal);
        }
        catch (FormatException) { return false; }
        catch (JsonException) { return false; }
        finally
        {
            if (payload is not null) CryptographicOperations.ZeroMemory(payload);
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
