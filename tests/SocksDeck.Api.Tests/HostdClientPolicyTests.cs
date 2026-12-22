using Microsoft.Extensions.Configuration;
using SocksDeck.Api.HostManagement;

namespace SocksDeck.Api.Tests;

internal static class HostdClientPolicyTests
{
    public static void Run()
    {
        Check(HostdClient.IsReadableUnit("socksdeck-api.service"),
            "the API service may be inspected");
        Check(HostdClient.IsReadableUnit("postgresql.service"),
            "PostgreSQL status may be inspected");
        Check(HostdClient.IsReadableUnit("caddy.service"),
            "Caddy status may be inspected");

        Check(!HostdClient.IsMutableUnit("socksdeck-api.service"),
            "the control API cannot be stopped by hostd operations");
        Check(!HostdClient.IsMutableUnit("postgresql.service"),
            "the database cannot be stopped by hostd operations");
        Check(!HostdClient.IsMutableUnit("caddy.service"),
            "the management ingress cannot be stopped by hostd operations");
        Check(HostdClient.IsMutableUnit("xray.service"),
            "Xray lifecycle operations are allowed");
        Check(HostdClient.IsMutableUnit("sing-box.service"),
            "sing-box lifecycle operations are allowed");
        Check(HostdClient.IsMutableUnit("3proxy.service"),
            "3proxy lifecycle operations are allowed");
        Check(!HostdClient.IsReadableUnit("ssh.service"),
            "arbitrary system services are not visible");
        Check(!HostdClient.IsMutableUnit("ssh.service"),
            "arbitrary system services cannot be controlled");

        var cloudConfiguration = new ConfigurationBuilder().Build();
        Check(!new HostdClient(cloudConfiguration).IsStandalone,
            "Cloud mode does not enable the local privileged host broker");
        var standaloneConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["SocksDeck:Deployment:Mode"] = "standalone"
            }).Build();
        Check(new HostdClient(standaloneConfiguration).IsStandalone,
            "standalone mode enables the local privileged host broker");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException($"Hostd policy test failed: {description}.");
    }
}
