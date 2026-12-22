using System.Net;
using SocksDeck.Agent.Protocol;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent.Runtime;

public sealed class AgentRunner(
    HttpClient httpClient,
    AgentKeyStore keyStore,
    AgentStateStore stateStore)
{
    private static readonly TimeSpan HeartbeatInterval = TimeSpan.FromSeconds(30);
    private static readonly TimeSpan InitialRetryDelay = TimeSpan.FromSeconds(5);
    private static readonly TimeSpan MaximumRetryDelay = TimeSpan.FromSeconds(60);

    public async Task<int> RunAsync(CancellationToken cancellationToken)
    {
        var state = stateStore.Load();
        using var privateKey = keyStore.LoadPrivateKey();
        var retryDelay = InitialRetryDelay;

        Console.WriteLine("SocksDeck Agent started.");
        Console.WriteLine("Node: " + state.NodeId.ToString("D"));
        Console.WriteLine("Control plane: " + state.ServerUrl);
        Console.WriteLine("Heartbeat interval: 30 seconds. Press Ctrl+C to stop.");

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
                    Console.WriteLine("Heartbeat accepted: " + DateTimeOffset.UtcNow.ToString("O"));
                    await Task.Delay(AddJitter(HeartbeatInterval), cancellationToken);
                    continue;
                }

                if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
                {
                    Console.Error.WriteLine(
                        "Agent authentication rejected. The node may be disabled/revoked or its key is no longer valid. Stopping.");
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
                    Console.Error.WriteLine(
                        "Control plane temporarily unavailable (HTTP " + (int)response.StatusCode +
                        "). Retry in " + delay.TotalSeconds.ToString("0") + " seconds.");
                    await Task.Delay(delay, cancellationToken);
                    retryDelay = NextRetryDelay(retryDelay);
                    continue;
                }

                Console.Error.WriteLine(
                    "Heartbeat failed with non-retryable HTTP status " + (int)response.StatusCode + ". Stopping.");
                return 3;
            }
            catch (HttpRequestException exception)
            {
                Console.Error.WriteLine("Network error: " + exception.Message);
            }
            catch (TaskCanceledException) when (!cancellationToken.IsCancellationRequested)
            {
                Console.Error.WriteLine("Control plane request timed out.");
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

        Console.WriteLine("SocksDeck Agent stopped.");
        return 0;
    }

    private static TimeSpan NextRetryDelay(TimeSpan current) =>
        TimeSpan.FromSeconds(Math.Min(MaximumRetryDelay.TotalSeconds, current.TotalSeconds * 2));

    private static TimeSpan Clamp(TimeSpan requested) =>
        requested > MaximumRetryDelay ? MaximumRetryDelay : requested;

    private static TimeSpan AddJitter(TimeSpan interval) =>
        interval + TimeSpan.FromSeconds(Random.Shared.Next(-3, 4));
}
