using System.Text;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.Extensions.Configuration;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Tests;

internal static class ProtocolEngineServiceTests
{
    public static void Run()
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["SocksDeck:PublicHost"] = "panel.example.com"
            })
            .Build();
        var service = new ProtocolEngineService(
            connections: null!,
            executor: null!,
            dataProtection: new EphemeralDataProtectionProvider(),
            configuration: configuration);

        var xrayClient = new ProtocolClientRecord(
            Guid.NewGuid(), "xray", "vless-reality", "client01", "tenant.client01",
            true, null, DateTimeOffset.UtcNow, DateTimeOffset.UtcNow);
        var runtime = new ProtocolEngineRuntimeInfo(
            new ProtocolEngineApplyResult(
                true, true, 8443, 1, "PUBLICKEY1234567890", "0123456789abcdef",
                "www.microsoft.com", null),
            new ProtocolEngineApplyResult(
                true, true, 8388, 1, null, null, null, "SERVERKEYAAAAAAAAAAAAAA=="));

        var vless = service.BuildShareLink(
            xrayClient, "f0f0f0f0-1111-4222-8333-444444444444", runtime);
        Check(vless.StartsWith("vless://f0f0f0f0-1111-4222-8333-444444444444@panel.example.com:8443",
            StringComparison.Ordinal), "VLESS link uses the configured public host and runtime port");
        Check(vless.Contains("security=reality", StringComparison.Ordinal) &&
              vless.Contains("sni=www.microsoft.com", StringComparison.Ordinal) &&
              vless.Contains("pbk=PUBLICKEY1234567890", StringComparison.Ordinal) &&
              vless.Contains("sid=0123456789abcdef", StringComparison.Ordinal) &&
              vless.Contains("support-x25519mlkem768=true", StringComparison.Ordinal),
            "VLESS link includes REALITY public parameters");

        var shadowsocksClient = xrayClient with
        {
            ProtocolClientId = Guid.NewGuid(),
            Engine = "sing-box",
            Protocol = "shadowsocks-2022"
        };
        const string userKey = "USERKEYAAAAAAAAAAAAAA==";
        var shadowsocks = service.BuildShareLink(shadowsocksClient, userKey, runtime);
        Check(shadowsocks.StartsWith("ss://", StringComparison.Ordinal) &&
              shadowsocks.Contains("@panel.example.com:8388#", StringComparison.Ordinal),
            "Shadowsocks link uses the configured public host and runtime port");
        var encoded = shadowsocks["ss://".Length..].Split('@')[0]
            .Replace('-', '+').Replace('_', '/');
        encoded = encoded.PadRight(encoded.Length + ((4 - encoded.Length % 4) % 4), '=');
        var decoded = Encoding.UTF8.GetString(Convert.FromBase64String(encoded));
        Check(decoded == "2022-blake3-aes-128-gcm:SERVERKEYAAAAAAAAAAAAAA==:" + userKey,
            "Shadowsocks link combines server and user keys in the expected client credential");

        var invalidConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["SocksDeck:PublicHost"] = "https://panel.example.com"
            })
            .Build();
        var invalidService = new ProtocolEngineService(
            connections: null!,
            executor: null!,
            dataProtection: new EphemeralDataProtectionProvider(),
            configuration: invalidConfiguration);
        var rejected = false;
        try { invalidService.BuildShareLink(xrayClient, "client-secret", runtime); }
        catch (InvalidOperationException) { rejected = true; }
        Check(rejected, "share links reject a URL or invalid public-host configuration");

        var customConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["SocksDeck:PublicHost"] = "panel.example.com",
                ["SocksDeck:ProtocolEngines:XrayPort"] = "9443",
                ["SocksDeck:ProtocolEngines:SingBoxPort"] = "9399"
            })
            .Build();
        var customService = new ProtocolEngineService(
            connections: null!,
            executor: null!,
            dataProtection: new EphemeralDataProtectionProvider(),
            configuration: customConfiguration);
        Check(customService.XrayPort == 9443 && customService.SingBoxPort == 9399,
            "protocol engine service reads configured listener ports");
        var customRuntime = new ProtocolEngineRuntimeInfo(
            new ProtocolEngineApplyResult(
                true, true, 9443, 1, "PUBLICKEY1234567890", "0123456789abcdef",
                "www.microsoft.com", null),
            new ProtocolEngineApplyResult(
                true, true, 9399, 1, null, null, null, "SERVERKEYAAAAAAAAAAAAAA=="));
        var customVless = customService.BuildShareLink(
            xrayClient, "f0f0f0f0-1111-4222-8333-444444444444", customRuntime);
        var customShadowsocks = customService.BuildShareLink(shadowsocksClient, userKey, customRuntime);
        Check(customVless.Contains("@panel.example.com:9443?", StringComparison.Ordinal),
            "VLESS link uses a custom listener port");
        Check(customShadowsocks.Contains("@panel.example.com:9399#", StringComparison.Ordinal),
            "Shadowsocks link uses a custom listener port");

        var duplicatePortConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["SocksDeck:PublicHost"] = "panel.example.com",
                ["SocksDeck:ProtocolEngines:XrayPort"] = "9443",
                ["SocksDeck:ProtocolEngines:SingBoxPort"] = "9443"
            })
            .Build();
        var duplicateRejected = false;
        try
        {
            _ = new ProtocolEngineService(
                connections: null!,
                executor: null!,
                dataProtection: new EphemeralDataProtectionProvider(),
                configuration: duplicatePortConfiguration);
        }
        catch (InvalidOperationException) { duplicateRejected = true; }
        Check(duplicateRejected, "protocol engine rejects duplicate listener ports");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException($"Protocol engine service test failed: {description}.");
    }
}
