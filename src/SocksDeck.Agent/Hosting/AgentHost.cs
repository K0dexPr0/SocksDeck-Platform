using System.Net;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using SocksDeck.Agent.Hosting;
using SocksDeck.Agent.Inventory;
using SocksDeck.Agent.Runtime;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent;

public static class AgentHost
{
    public const string WindowsServiceName = "SocksDeckAgent";

    public static async Task<int> RunAsync()
    {
        Environment.ExitCode = 0;
        var builder = Host.CreateApplicationBuilder(Array.Empty<string>());

        if (OperatingSystem.IsWindows())
        {
            builder.Services.AddWindowsService(options =>
                options.ServiceName = WindowsServiceName);
        }
        else if (OperatingSystem.IsLinux())
        {
            builder.Services.AddSystemd();
        }
        else
        {
            throw new PlatformNotSupportedException("SocksDeck Agent service hosting supports Windows and Linux.");
        }

        builder.Services.AddSingleton(_ => new AgentKeyStore());
        builder.Services.AddSingleton<AgentStateStore>();
        builder.Services.AddSingleton<AgentTelemetryCollector>();
        builder.Services.AddSingleton<AgentCommandJournal>();
        builder.Services.AddSingleton<AgentCommandExecutor>();
        builder.Services.AddSingleton<HttpClient>(services =>
        {
            var state = services.GetRequiredService<AgentStateStore>().Load();
            var handler = new HttpClientHandler
            {
                AllowAutoRedirect = false,
                UseCookies = false
            };
            return new HttpClient(handler)
            {
                BaseAddress = new Uri(state.ServerUrl, UriKind.Absolute),
                Timeout = TimeSpan.FromSeconds(15)
            };
        });
        builder.Services.AddSingleton<AgentRunner>();
        builder.Services.AddHostedService<AgentWorker>();

        using var host = builder.Build();
        await host.RunAsync();
        return Environment.ExitCode;
    }
}
