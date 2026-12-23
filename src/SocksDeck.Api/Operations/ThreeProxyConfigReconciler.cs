using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace SocksDeck.Api.Operations;

/// <summary>
/// Reconciles proxy credentials and expirations from PostgreSQL into the root-owned
/// 3proxy configuration. The helper is idempotent and does not restart an unchanged service.
/// </summary>
public sealed class ThreeProxyConfigReconciler(
    ThreeProxyService proxy,
    ILogger<ThreeProxyConfigReconciler> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMinutes(1));
        do
        {
            try
            {
                await proxy.ReconcileAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception exception)
            {
                logger.LogWarning(exception, "3proxy configuration reconciliation failed; it will retry.");
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
