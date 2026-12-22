using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Authorization.Infrastructure;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;
using SocksDeck.Api.Security;

namespace SocksDeck.Api.Tests;

internal static class AuthenticationRegistrationTests
{
    public static void Run()
    {
        var noConfiguration = new ConfigurationBuilder().Build();
        var disabledServices = new ServiceCollection();
        disabledServices.AddSocksDeckAuthentication(noConfiguration);
        using (var disabledProvider = disabledServices.BuildServiceProvider())
        {
            Check(!disabledProvider.GetRequiredService<AuthenticationConfigurationStatus>().Configured,
                "OIDC is explicitly disabled when no authority or audience is configured");
        }

        var partialConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                [AuthenticationServiceCollectionExtensions.AuthorityKey] = "https://identity.example.test/"
            }).Build();
        CheckThrows(() => new ServiceCollection().AddSocksDeckAuthentication(partialConfiguration),
            "partial OIDC configuration fails closed");

        var httpConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                [AuthenticationServiceCollectionExtensions.AuthorityKey] = "http://identity.example.test/",
                [AuthenticationServiceCollectionExtensions.AudienceKey] = "socksdeck-api"
            }).Build();
        CheckThrows(() => new ServiceCollection().AddSocksDeckAuthentication(httpConfiguration),
            "non-HTTPS OIDC authority is rejected");

        var validConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                [AuthenticationServiceCollectionExtensions.AuthorityKey] = "https://identity.example.test/",
                [AuthenticationServiceCollectionExtensions.AudienceKey] = "socksdeck-api"
            }).Build();
        var services = new ServiceCollection();
        services.AddSocksDeckAuthentication(validConfiguration);
        using var provider = services.BuildServiceProvider();

        Check(provider.GetRequiredService<AuthenticationConfigurationStatus>().Configured,
            "OIDC is enabled only with complete HTTPS configuration");

        var jwt = provider.GetRequiredService<IOptionsMonitor<JwtBearerOptions>>()
            .Get(JwtBearerDefaults.AuthenticationScheme);
        Check(jwt.RequireHttpsMetadata, "OIDC metadata requires HTTPS");
        Check(!jwt.MapInboundClaims, "OIDC claims are not silently remapped");
        Check(!jwt.SaveToken, "validated bearer tokens are not persisted in authentication properties");
        Check(!jwt.IncludeErrorDetails, "JWT validation details are not disclosed to clients");
        Check(jwt.TokenValidationParameters.ValidateIssuer, "JWT issuer validation is mandatory");
        Check(jwt.TokenValidationParameters.ValidateAudience, "JWT audience validation is mandatory");
        Check(jwt.TokenValidationParameters.ValidateLifetime, "JWT lifetime validation is mandatory");
        Check(jwt.TokenValidationParameters.ValidateIssuerSigningKey, "JWT signing-key validation is mandatory");
        Check(jwt.TokenValidationParameters.RequireSignedTokens, "unsigned JWTs are rejected");
        Check(jwt.TokenValidationParameters.RequireExpirationTime, "JWT expiry is mandatory");
        Check(jwt.TokenValidationParameters.ClockSkew == TimeSpan.FromSeconds(60),
            "JWT clock skew is bounded to 60 seconds");
        Check(jwt.TokenValidationParameters.ValidAlgorithms?.ToHashSet().SetEquals(new[]
            {
                SecurityAlgorithms.RsaSha256,
                SecurityAlgorithms.EcdsaSha256,
                SecurityAlgorithms.RsaSsaPssSha256
            }) == true, "JWT algorithms are restricted to the explicit supported allowlist");

        var authorization = provider.GetRequiredService<IOptions<AuthorizationOptions>>().Value;
        var authenticatedPolicy = authorization.GetPolicy(AuthenticationServiceCollectionExtensions.PolicyName);
        var platformPolicy = authorization.GetPolicy(AuthenticationServiceCollectionExtensions.PlatformHostReadPolicyName);
        Check(authenticatedPolicy?.Requirements.OfType<ClaimsAuthorizationRequirement>()
            .Any(requirement => requirement.ClaimType == "sub") == true,
            "authenticated policy requires a stable subject claim");
        Check(platformPolicy?.Requirements.OfType<ClaimsAuthorizationRequirement>()
            .Any(requirement => requirement.ClaimType == AuthenticationServiceCollectionExtensions.PlatformHostReadClaim) == true,
            "host inventory requires a separate platform permission claim");
    }

    private static void CheckThrows(Action action, string description)
    {
        var rejected = false;
        try { action(); }
        catch (InvalidOperationException) { rejected = true; }
        Check(rejected, description);
    }

    private static void Check(bool condition, string description)
    {
        if (!condition) throw new InvalidOperationException($"Authentication registration test failed: {description}.");
    }
}
