using Microsoft.Extensions.Hosting;
using SocksDeck.Api.HostManagement;
using SocksDeck.Api.Security;
using SocksDeck.Api.Tenancy;

namespace SocksDeck.Api.ProxyManagement;

public sealed class ProxyExpiryWorker(
    IServiceScopeFactory scopeFactory,
    HostdClient hostd,
    ILogger<ProxyExpiryWorker> logger) : BackgroundService
{
    private static readonly TimeSpan InitialDelay = TimeSpan.FromSeconds(20);
    private static readonly TimeSpan ReconcileInterval = TimeSpan.FromMinutes(1);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!hostd.IsStandalone)
            return;

        try
        {
            await Task.Delay(InitialDelay, stoppingToken);
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
        {
            return;
        }

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await ReconcileLocalTenantAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception exception)
            {
                logger.LogWarning(exception,
                    "SocksDeck proxy expiry reconciliation failed; it will retry on the next cycle.");
            }

            try
            {
                await Task.Delay(ReconcileInterval, stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
        }
    }

    private async Task ReconcileLocalTenantAsync(CancellationToken cancellationToken)
    {
        await using var scope = scopeFactory.CreateAsyncScope();
        var authentication = scope.ServiceProvider.GetRequiredService<LocalAuthenticationService>();
        var owner = await authentication.GetLocalOwnerContextAsync(cancellationToken);
        if (owner is null)
            return;

        var resolver = scope.ServiceProvider.GetRequiredService<TenantMembershipResolver>();
        var proxies = scope.ServiceProvider.GetRequiredService<ProxyManagementService>();
        await using var session = await resolver.OpenTenantSessionAsync(
            owner.Issuer, owner.Subject, owner.TenantId, cancellationToken);
        var result = await proxies.ReconcileAsync(session, owner.TenantId, cancellationToken);
        await session.CommitAsync(cancellationToken);

        if (!result.Success)
            logger.LogWarning("Proxy configuration reconciliation returned {Error}.", result.Error);
    }
}
