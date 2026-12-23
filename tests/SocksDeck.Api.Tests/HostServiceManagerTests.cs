using Microsoft.Extensions.Configuration;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

internal static class HostServiceManagerTests
{
    public static async Task RunAsync()
    {
        if (!OperatingSystem.IsLinux()) return;
        var directory = Path.Combine(Path.GetTempPath(), "socksdeck-host-services-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            var allowlist = Path.Combine(directory, "allowlist");
            await File.WriteAllTextAsync(allowlist, """
                # root-owned allowlist fixture
                nginx.service
                3proxy.service
                ssh.service;reboot
                nginx.service
                invalid unit.service
                """);
            var configuration = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["SocksDeck:Host:ManagedServicesAllowlist"] = allowlist,
                    ["SocksDeck:Host:ExecutorSocket"] = Path.Combine(directory, "missing.sock")
                }).Build();
            var manager = new HostServiceManager(configuration);
            var allowed = manager.GetAllowedServices();
            Check(allowed.SequenceEqual(new[] { "3proxy.service", "nginx.service" }),
                "host service manager filters invalid entries, removes duplicates and sorts the allowlist");

            var unlistedRejected = false;
            try { await manager.ExecuteAsync("stop", "ssh.service"); }
            catch (ArgumentException) { unlistedRejected = true; }
            Check(unlistedRejected, "host service manager rejects a unit outside the administrator allowlist");

            var operationRejected = false;
            try { await manager.ExecuteAsync("shell", "nginx.service"); }
            catch (ArgumentException) { operationRejected = true; }
            Check(operationRejected, "host service manager rejects arbitrary operation verbs");

            var executorUnavailable = false;
            try { await manager.ExecuteAsync("start", "nginx.service"); }
            catch (HostServiceExecutorUnavailableException) { executorUnavailable = true; }
            Check(executorUnavailable, "host service manager fails closed when the privileged socket is absent");
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException($"Host service manager test failed: {description}.");
    }
}
