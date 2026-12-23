using SocksDeck.Api.Security;

namespace SocksDeck.Api.Tests;

internal static class LocalAuthenticationInputValidatorTests
{
    public static void Run()
    {
        Check(LocalAuthenticationInputValidator.TryNormalizeEmail(
            "Admin.User@Example.test", out var normalized) && normalized == "admin.user@example.test",
            "email is normalized to lowercase");
        Check(!LocalAuthenticationInputValidator.TryNormalizeEmail("admin @example.test", out _),
            "email containing whitespace is rejected");
        Check(!LocalAuthenticationInputValidator.TryNormalizeEmail("not-an-email", out _),
            "malformed email is rejected");
        Check(!LocalAuthenticationInputValidator.TryNormalizeEmail("a@@example.test", out _),
            "email with multiple separators is rejected");

        Check(LocalAuthenticationInputValidator.IsPasswordAcceptable("Long-Unique-Password-42"),
            "password with at least twelve characters is accepted");
        Check(!LocalAuthenticationInputValidator.IsPasswordAcceptable("short"),
            "short password is rejected");
        Check(!LocalAuthenticationInputValidator.IsPasswordAcceptable(new string('x', 129)),
            "oversized password is rejected");
        Check(!LocalAuthenticationInputValidator.IsPasswordAcceptable("LongPassword\n123"),
            "password containing control characters is rejected");

        Check(LocalAuthenticationInputValidator.IsTenantSlugAcceptable("my-vps-01"),
            "lowercase tenant slug is accepted");
        Check(!LocalAuthenticationInputValidator.IsTenantSlugAcceptable("My-VPS"),
            "uppercase tenant slug is rejected");
        Check(!LocalAuthenticationInputValidator.IsTenantSlugAcceptable("ab"),
            "short tenant slug is rejected");
        Check(!LocalAuthenticationInputValidator.IsTenantSlugAcceptable("bad slug"),
            "tenant slug containing spaces is rejected");
        Check(LocalAuthenticationInputValidator.IsTenantDisplayNameAcceptable("SocksDeck VPS"),
            "tenant display name is accepted");
        Check(!LocalAuthenticationInputValidator.IsTenantDisplayNameAcceptable("   "),
            "empty tenant display name is rejected");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException($"Local authentication validation test failed: {description}.");
    }
}
