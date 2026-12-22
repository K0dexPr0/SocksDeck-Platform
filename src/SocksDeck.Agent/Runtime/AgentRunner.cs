using System.Net;
using Microsoft.Extensions.Logging;
using SocksDeck.Agent.Protocol;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent.Runtime;

public sealed class AgentRunner(
    HttpClient httpClient,
    AgentKeyStore keyStore,
    AgentStateStore stateStore,
    ILogger<AgentRunner> logger)
{
    private static readonly TimeSpan HeartbeatInterval = TimeSpan.FromSeconds(30);
    private static readonly TimeSpan InitialRetryDelay = TimeSpan.FromSeconds(5);
    private static readonly TimeSpan MaximumRetryDelay = TimeSpan.FromSeconds(60);

    public async Task<int> RunAsync(CancellationToken cancellationToken)
    {
        var state = stateStore.Load();
        using var privateKey = keyStore.LoadPrivateKey();
        var retryDelay = InitialRetryDelay;

        logger.LogInformation(
            "SocksDeck Agent started for node {NodeId} against {ControlPlane}. Heartbeat interval: 30 seconds.",
            state.NodeId, state.ServerUrl);

        while (!cancellationToken.IsCancellationRequested)
        {
            try
            {
                var signed = AgentRequestSigner.CreateHeartbeat(privateKey, state.NodeId);
                using var request = new HttpRequestMessage(
                    HttpMethod.Post, AgentRequestSigner.HeartbeatPath);
                request.Headers.TryAddWithoutValidation("X-SocksDeck-Node-Id", state.NodeId.ToString("D"));
                request.Headers.TryAddWithoutValidation("X-SocksDeck-Timestamp", signed.Timestamp);
                request.Headers.TryAddWithoutValidation("X-SocksDeck-Nonce", signed.Nonce);
                request.Headers.TryAddWithoutValidation("X-SocksDeck-Signature", signed.Signature);

                using var response = await httpClient.SendAsync(
                    request, HttpCompletionOption.ResponseHeadersRead, cancellationToken);

                if (response.StatusCode == HttpStatusCode.NoContent)
                {
                    retryDelay = InitialRetryDelay;
                    logger.LogDebug("Heartbeat accepted for node {NodeId} at {HeartbeatTime}.",
                        state.NodeId, DateTimeOffset.UtcNow);
                    await Task.Delay(AddJitter(HeartbeatInterval), cancellationToken);
                    continue;
                }

                if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                {
                    logger.LogError(
                        "Agent authentication rejected for node {NodeId}. The node may be disabled/revoked or its key is no longer valid. Stopping.",
                        state.NodeId);
                    return 2;
                }

                if (response.StatusCode == HttpStatusCode.TooManyRequests ||
                    response.StatusCode == HttpStatusCode.ServiceUnavailable ||
                    (int)response.StatusCode >= 500)
                {
                    var retryAfter = response.Headers.RetryAfter?.Delta;
                    var delay = retryAfter is not null && retryAfter > TimeSpan.Zero
                        ? Clamp(retryAfter.Value)
                        : retryDelay;
                    logger.LogWarning(
                        "Control plane returned HTTP {StatusCode}; retrying node {NodeId} in {DelaySeconds} seconds.",
                        (int)response.StatusCode, state.NodeId, delay.TotalSeconds);
                    await Task.Delay(delay, cancellationToken);
                    retryDelay = NextRetryDelay(retryDelay);
                    continue;
                }

                logger.LogError(
                    "Heartbeat for node {NodeId} failed with non-retryable HTTP status {StatusCode}. Stopping.",
                    state.NodeId, (int)response.StatusCode);
                return 3;
            }
            catch (HttpRequestException exception)
            {
                logger.LogWarning(exception, "Network error while sending heartbeat for node {NodeId}.", state.NodeId);
            }
            catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
            {
                logger.LogWarning("Control plane request timed out for node {NodeId}.", state.NodeId);
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                break;
            }

            try
            {
                await Task.Delay(retryDelay, cancellationToken);
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                break;
            }
            retryDelay = NextRetryDelay(retryDelay);
        }

        logger.LogInformation("SocksDeck Agent stopped for node {NodeId}.", state.NodeId);
        return 0;
    }

    private static TimeSpan NextRetryDelay(TimeSpan current) =>
        TimeSpan.FromSeconds(Math.Min(MaximumRetryDelay.TotalSeconds, current.TotalSeconds * 2));

    private static TimeSpan Clamp(TimeSpan requested) =>
        requested > MaximumRetryDelay ? MaximumRetryDelay : requested;

    private static TimeSpan AddJitter(TimeSpan interval) =>
        interval + TimeSpan.FromSeconds(Random.Shared.Next(-3, 4));
}
