using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.Extensions.Logging;
using SocksDeck.Agent.Inventory;
using SocksDeck.Agent.Protocol;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent.Runtime;

public sealed class AgentRunner(
    HttpClient httpClient,
    AgentKeyStore keyStore,
    AgentStateStore stateStore,
    AgentTelemetryCollector telemetryCollector,
    AgentCommandJournal commandJournal,
    AgentCommandExecutor commandExecutor,
    ILogger<AgentRunner> logger)
{
    private static readonly TimeSpan HeartbeatInterval = TimeSpan.FromSeconds(15);
    private static readonly TimeSpan TelemetryInterval = TimeSpan.FromMinutes(5);
    private static readonly TimeSpan InitialRetryDelay = TimeSpan.FromSeconds(5);
    private static readonly TimeSpan MaximumRetryDelay = TimeSpan.FromSeconds(60);
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        UnmappedMemberHandling = JsonUnmappedMemberHandling.Disallow
    };

    public async Task<int> RunAsync(CancellationToken cancellationToken)
    {
        var state = stateStore.Load();
        using var privateKey = keyStore.LoadPrivateKey();
        var retryDelay = InitialRetryDelay;
        var nextTelemetryAt = DateTimeOffset.MinValue;

        logger.LogInformation(
            "SocksDeck Agent started for node {NodeId} against {ControlPlane}. Signed heartbeat and command poll interval: 15 seconds; telemetry interval: 5 minutes.",
            state.NodeId, state.ServerUrl);

        while (!cancellationToken.IsCancellationRequested)
        {
            try
            {
                var signed = AgentRequestSigner.CreateHeartbeat(privateKey, state.NodeId);
                using var request = new HttpRequestMessage(HttpMethod.Post, AgentRequestSigner.HeartbeatPath);
                AddAuthenticationHeaders(request, state.NodeId, signed.Timestamp, signed.Nonce, signed.Signature);
                using var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);

                if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                {
                    logger.LogError("Agent authentication rejected for node {NodeId}; stopping.", state.NodeId);
                    return 2;
                }

                if (response.StatusCode == HttpStatusCode.NoContent)
                {
                    retryDelay = InitialRetryDelay;
                    if (DateTimeOffset.UtcNow >= nextTelemetryAt)
                    {
                        if (!await TrySendTelemetryAsync(privateKey, state.NodeId, cancellationToken))
                        {
                            logger.LogError("Telemetry authentication rejected for node {NodeId}; stopping.", state.NodeId);
                            return 2;
                        }
                        nextTelemetryAt = DateTimeOffset.UtcNow.Add(TelemetryInterval);
                    }

                    if (!await FlushPendingResultsAsync(privateKey, state.NodeId, cancellationToken))
                    {
                        logger.LogError("Command result authentication rejected for node {NodeId}; stopping.", state.NodeId);
                        return 2;
                    }
                    // Drain the durable outbox gradually. A control-plane outage must not
                    // turn one heartbeat into hundreds of repeated result POST requests.
                    if (commandJournal.GetPending().Count > 0)
                    {
                        await Task.Delay(AddJitter(HeartbeatInterval), cancellationToken);
                        continue;
                    }
                    if (!commandJournal.CanAcceptNewCommand)
                    {
                        logger.LogError("Agent command outbox is full, including quarantined dead letters; refusing to poll or execute additional commands for node {NodeId}.", state.NodeId);
                        await Task.Delay(AddJitter(HeartbeatInterval), cancellationToken);
                        continue;
                    }

                    if (!await PollAndProcessCommandAsync(privateKey, state.NodeId, cancellationToken))
                    {
                        logger.LogError("Command polling authentication rejected for node {NodeId}; stopping.", state.NodeId);
                        return 2;
                    }

                    await Task.Delay(AddJitter(HeartbeatInterval), cancellationToken);
                    continue;
                }

                if (IsTransient(response.StatusCode))
                {
                    var retryAfter = response.Headers.RetryAfter?.Delta;
                    var delay = retryAfter is not null && retryAfter > TimeSpan.Zero ? Clamp(retryAfter.Value) : retryDelay;
                    logger.LogWarning("Control plane returned HTTP {StatusCode}; retrying node {NodeId} in {DelaySeconds} seconds.",
                        (int)response.StatusCode, state.NodeId, delay.TotalSeconds);
                    await Task.Delay(delay, cancellationToken);
                    retryDelay = NextRetryDelay(retryDelay);
                    continue;
                }

                logger.LogError("Heartbeat for node {NodeId} failed with non-retryable HTTP status {StatusCode}.",
                    state.NodeId, (int)response.StatusCode);
                return 3;
            }
            catch (HttpRequestException exception)
            {
                logger.LogWarning(exception, "Network error while communicating with the control plane for node {NodeId}.", state.NodeId);
            }
            catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
            {
                logger.LogWarning("Control plane request timed out for node {NodeId}.", state.NodeId);
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception exception) when (exception is IOException || exception is InvalidDataException || exception is UnauthorizedAccessException || exception is JsonException || exception is CryptographicException || exception is InvalidOperationException || exception is ArgumentException)
            {
                logger.LogError(exception, "Agent command processing failed safely for node {NodeId}; no arbitrary command was executed.", state.NodeId);
            }

            try { await Task.Delay(retryDelay, cancellationToken); }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { break; }
            retryDelay = NextRetryDelay(retryDelay);
        }

        logger.LogInformation("SocksDeck Agent stopped for node {NodeId}.", state.NodeId);
        return 0;
    }

    private async Task<bool> PollAndProcessCommandAsync(ECDsa privateKey, Guid nodeId, CancellationToken cancellationToken)
    {
        var signed = AgentRequestSigner.CreateCommandPoll(privateKey, nodeId);
        using var request = new HttpRequestMessage(HttpMethod.Get, AgentRequestSigner.CommandPollPath);
        AddAuthenticationHeaders(request, nodeId, signed.Timestamp, signed.Nonce, signed.Signature);
        using var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);

        if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden) return false;
        if (response.StatusCode == HttpStatusCode.NoContent) return true;
        if (response.StatusCode != HttpStatusCode.OK)
        {
            logger.LogWarning("Command poll for node {NodeId} returned HTTP {StatusCode}.", nodeId, (int)response.StatusCode);
            return true;
        }

        var command = await response.Content.ReadFromJsonAsync<AgentCommandEnvelope>(JsonOptions, cancellationToken);
        if (command is null || command.CommandId == Guid.Empty || command.SequenceNumber <= 0 ||
            !IsCanonicalSha256(command.PayloadSha256) || command.ExpiresAt <= DateTimeOffset.UtcNow)
        {
            logger.LogWarning("Control plane returned an invalid or expired command envelope for node {NodeId}.", nodeId);
            return true;
        }

        var existing = commandJournal.Find(command.CommandId);
        if (existing is not null)
        {
            if (!string.Equals(existing.PayloadSha256, command.PayloadSha256, StringComparison.Ordinal))
                throw new InvalidDataException("A command ID was redelivered with a different payload hash; refusing execution.");
            if (existing.IsDeadLetter)
            {
                logger.LogError("Command {CommandId} is quarantined in the local dead-letter journal after permanent HTTP {StatusCode}; refusing duplicate execution.",
                    command.CommandId, existing.LastHttpStatus);
                return true;
            }
            return await PostPendingResultAsync(privateKey, nodeId, existing, cancellationToken);
        }

        byte[] resultPayload;
        try
        {
            resultPayload = await commandExecutor.ExecuteAsync(command, cancellationToken);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { throw; }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or InvalidOperationException or ArgumentException or JsonException)
        {
            logger.LogWarning(exception, "Read-only operation {Operation} failed for command {CommandId}.", command.Operation, command.CommandId);
            var result = JsonSerializer.SerializeToElement(new { status = "failed", errorCode = "execution_failed" }, JsonOptions);
            resultPayload = JsonSerializer.SerializeToUtf8Bytes(
                new AgentCommandResultRequest(command.CommandId, command.PayloadSha256, "failed", "execution_failed", result), JsonOptions);
        }

        try
        {
            var pending = new PendingAgentCommandResult(command.CommandId, command.PayloadSha256,
                Convert.ToBase64String(resultPayload), DateTimeOffset.UtcNow);
            commandJournal.Store(pending);
            return await PostPendingResultAsync(privateKey, nodeId, pending, cancellationToken);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(resultPayload);
        }
    }

    private async Task<bool> FlushPendingResultsAsync(ECDsa privateKey, Guid nodeId, CancellationToken cancellationToken)
    {
        // At most one result is attempted per heartbeat. Remaining entries stay durable
        // and are retried on subsequent cycles, including after transient HTTP failures.
        var pending = commandJournal.GetNextDue(DateTimeOffset.UtcNow);
        return pending is null || await PostPendingResultAsync(privateKey, nodeId, pending, cancellationToken);
    }

    private async Task<bool> PostPendingResultAsync(
        ECDsa privateKey, Guid nodeId, PendingAgentCommandResult pending, CancellationToken cancellationToken)
    {
        if (pending.NextAttemptAt is { } nextAttempt && nextAttempt > DateTimeOffset.UtcNow)
            return true;

        var payload = Convert.FromBase64String(pending.ResultPayloadBase64);
        try
        {
            var signed = AgentRequestSigner.CreateCommandResult(privateKey, nodeId, payload);
            using var request = new HttpRequestMessage(HttpMethod.Post, AgentRequestSigner.CommandResultPath)
            {
                Content = new ByteArrayContent(payload)
            };
            request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json");
            AddAuthenticationHeaders(request, nodeId, signed.Timestamp, signed.Nonce, signed.Signature);
            using var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);

            if (response.StatusCode == HttpStatusCode.NoContent)
            {
                commandJournal.Remove(pending.CommandId);
                logger.LogDebug("Command result {CommandId} acknowledged by control plane.", pending.CommandId);
                return true;
            }
            if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                return false;
            if (IsTransientResultStatus(response.StatusCode))
            {
                var retryAfter = response.Headers.RetryAfter?.Delta;
                if (retryAfter is null && response.Headers.RetryAfter?.Date is { } retryDate)
                    retryAfter = retryDate - DateTimeOffset.UtcNow;
                commandJournal.ScheduleRetry(pending.CommandId, (int)response.StatusCode, retryAfter);
                logger.LogWarning("Command result {CommandId} remains in durable outbox; retry scheduled after transient HTTP {StatusCode}.",
                    pending.CommandId, (int)response.StatusCode);
                return true;
            }

            // Preserve permanent rejections (including stale-lease 409) in the same
            // bounded journal, but remove them from the active delivery head. This
            // prevents head-of-line blocking without silently deleting evidence.
            commandJournal.MarkDeadLetter(pending.CommandId, (int)response.StatusCode);
            logger.LogError("Command result {CommandId} was quarantined after permanent HTTP {StatusCode}; payload retained in the local dead-letter journal.",
                pending.CommandId, (int)response.StatusCode);
            return true;
        }
        catch (HttpRequestException exception)
        {
            commandJournal.ScheduleRetry(pending.CommandId, null);
            logger.LogWarning(exception, "Network error delivering command result {CommandId}; durable retry scheduled.", pending.CommandId);
            return true;
        }
        catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            commandJournal.ScheduleRetry(pending.CommandId, null);
            logger.LogWarning("Command result {CommandId} timed out; durable retry scheduled.", pending.CommandId);
            return true;
        }
        finally
        {
            CryptographicOperations.ZeroMemory(payload);
        }
    }

    private async Task<bool> TrySendTelemetryAsync(ECDsa privateKey, Guid nodeId, CancellationToken cancellationToken)
    {
        byte[] payload = [];
        try
        {
            var snapshot = await telemetryCollector.CollectAsync(cancellationToken);
            payload = JsonSerializer.SerializeToUtf8Bytes(snapshot, JsonOptions);
            var signed = AgentRequestSigner.CreateTelemetry(privateKey, nodeId, payload);
            using var request = new HttpRequestMessage(HttpMethod.Post, AgentRequestSigner.TelemetryPath)
            {
                Content = new ByteArrayContent(payload)
            };
            request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json");
            AddAuthenticationHeaders(request, nodeId, signed.Timestamp, signed.Nonce, signed.Signature);
            using var response = await httpClient.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
            if (response.StatusCode == HttpStatusCode.NoContent) return true;
            if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden) return false;
            logger.LogWarning("Host telemetry for node {NodeId} was not accepted (HTTP {StatusCode}).",
                nodeId, (int)response.StatusCode);
            return true;
        }
        catch (HttpRequestException exception)
        {
            logger.LogWarning(exception, "Network error while sending telemetry for node {NodeId}.", nodeId);
            return true;
        }
        catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            logger.LogWarning("Telemetry request timed out for node {NodeId}.", nodeId);
            return true;
        }
        catch (Exception exception) when (exception is ArgumentException or JsonException or CryptographicException or IOException or UnauthorizedAccessException)
        {
            logger.LogWarning(exception, "Telemetry collection or signing failed for node {NodeId}.", nodeId);
            return true;
        }
        finally
        {
            if (payload.Length > 0) CryptographicOperations.ZeroMemory(payload);
        }
    }

    private static void AddAuthenticationHeaders(HttpRequestMessage request, Guid nodeId, string timestamp, string nonce, string signature)
    {
        request.Headers.TryAddWithoutValidation("X-SocksDeck-Node-Id", nodeId.ToString("D"));
        request.Headers.TryAddWithoutValidation("X-SocksDeck-Timestamp", timestamp);
        request.Headers.TryAddWithoutValidation("X-SocksDeck-Nonce", nonce);
        request.Headers.TryAddWithoutValidation("X-SocksDeck-Signature", signature);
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
            return bytes.Length == 32 && AgentRequestSigner.EncodeBase64Url(bytes) == value;
        }
        catch (FormatException) { return false; }
    }

    private static bool IsTransient(HttpStatusCode status) =>
        status == HttpStatusCode.TooManyRequests || status == HttpStatusCode.ServiceUnavailable || (int)status >= 500;

    private static bool IsTransientResultStatus(HttpStatusCode status) =>
        (int)status is 408 or 425 or 429 || (int)status >= 500;

    private static TimeSpan NextRetryDelay(TimeSpan current) =>
        TimeSpan.FromSeconds(Math.Min(MaximumRetryDelay.TotalSeconds, current.TotalSeconds * 2));

    private static TimeSpan Clamp(TimeSpan requested) => requested > MaximumRetryDelay ? MaximumRetryDelay : requested;

    private static TimeSpan AddJitter(TimeSpan interval) => interval + TimeSpan.FromSeconds(Random.Shared.Next(-3, 4));
}
