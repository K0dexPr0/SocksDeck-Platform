using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using SocksDeck.Agent.Runtime;

namespace SocksDeck.Agent.Hosting;

public sealed class AgentWorker(
    AgentRunner runner,
    IHostApplicationLifetime applicationLifetime,
    ILogger<AgentWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        try
        {
            var exitCode = await runner.RunAsync(stoppingToken);
            Environment.ExitCode = exitCode;
            if (exitCode != 0)
                logger.LogError("SocksDeck Agent stopped with exit code {ExitCode}.", exitCode);
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
        {
            logger.LogInformation("SocksDeck Agent is stopping.");
        }
        catch (Exception exception)
        {
            Environment.ExitCode = 1;
            logger.LogCritical(exception, "SocksDeck Agent terminated unexpectedly.");
        }
        finally
        {
            applicationLifetime.StopApplication();
        }
    }
}
