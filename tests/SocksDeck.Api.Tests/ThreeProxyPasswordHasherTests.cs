using Microsoft.Extensions.Configuration;
using SocksDeck.Api.ProxyManagement;

namespace SocksDeck.Api.Tests;

internal static class ThreeProxyPasswordHasherTests
{
    public static async Task RunAsync()
    {
        var hasher = new ThreeProxyPasswordHasher(new ConfigurationBuilder().Build());
        await ExpectArgumentExceptionAsync(
            () => hasher.HashAsync("short"),
            "proxy password shorter than twelve characters is rejected");
        await ExpectArgumentExceptionAsync(
            () => hasher.HashAsync(new string('x', 129)),
            "proxy password longer than 128 characters is rejected");
        await ExpectArgumentExceptionAsync(
            () => hasher.HashAsync("Valid-Length-Password\n"),
            "proxy password containing control characters is rejected");
    }

    private static async Task ExpectArgumentExceptionAsync(
        Func<Task<string>> action, string description)
    {
        try
        {
            _ = await action();
        }
        catch (ArgumentException)
        {
            return;
        }
        throw new InvalidOperationException($"3proxy password hasher test failed: {description}.");
    }
}
