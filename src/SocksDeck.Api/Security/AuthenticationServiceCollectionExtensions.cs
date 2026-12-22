using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;

namespace SocksDeck.Api.Security;

public sealed record AuthenticationConfigurationStatus(bool Configured);

public static class AuthenticationServiceCollectionExtensions
{
    public const string AuthorityKey = "SocksDeck:Authentication:Authority";
    public const string AudienceKey = "SocksDeck:Authentication:Audience";
    public const string PolicyName = "SocksDeckAuthenticated";
    public const string PlatformHostReadPolicyName = "SocksDeckPlatformHostRead";
    public const string PlatformHostReadClaim = "socksdeck:platform:host.read";

    private static readonly string[] AllowedAlgorithms =
    [
        SecurityAlgorithms.RsaSha256,
        SecurityAlgorithms.EcdsaSha256,
        SecurityAlgorithms.RsaSsaPssSha256
    ];

    public static IServiceCollection AddSocksDeckAuthentication(
        this IServiceCollection services, IConfiguration configuration)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(configuration);

        var authority = configuration[AuthorityKey];
        var audience = configuration[AudienceKey];
        var hasAuthority = !string.IsNullOrWhiteSpace(authority);
        var hasAudience = !string.IsNullOrWhiteSpace(audience);

        if (!hasAuthority && !hasAudience)
        {
            services.AddSingleton(new AuthenticationConfigurationStatus(false));
            services.AddAuthorization();
            return services;
        }

        if (!hasAuthority || !hasAudience)
            throw new InvalidOperationException(
                "OIDC authentication requires both SocksDeck:Authentication:Authority and Audience.");

        if (!Uri.TryCreate(authority, UriKind.Absolute, out var authorityUri) ||
            authorityUri.Scheme != Uri.UriSchemeHttps ||
            string.IsNullOrWhiteSpace(authorityUri.Host))
            throw new InvalidOperationException("OIDC Authority must be an absolute HTTPS issuer URL.");

        if (audience!.Length > 256 || audience.Any(char.IsControl))
            throw new InvalidOperationException("OIDC Audience is invalid.");

        services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
            .AddJwtBearer(options =>
            {
                options.Authority = authorityUri.AbsoluteUri.TrimEnd('/');
                options.Audience = audience;
                options.RequireHttpsMetadata = true;
                options.MapInboundClaims = false;
                options.SaveToken = false;
                options.IncludeErrorDetails = false;
                options.BackchannelTimeout = TimeSpan.FromSeconds(10);
                options.TokenValidationParameters = new TokenValidationParameters
                {
                    ValidateIssuer = true,
                    ValidateAudience = true,
                    ValidateLifetime = true,
                    ValidateIssuerSigningKey = true,
                    RequireSignedTokens = true,
                    RequireExpirationTime = true,
                    ClockSkew = TimeSpan.FromSeconds(60),
                    ValidAlgorithms = AllowedAlgorithms
                };
                options.Events = new JwtBearerEvents
                {
                    OnTokenValidated = context =>
                    {
                        if (string.IsNullOrWhiteSpace(context.Principal?.FindFirst("sub")?.Value))
                            context.Fail("The validated token must contain a subject claim.");
                        return Task.CompletedTask;
                    }
                };
            });

        services.AddAuthorization(options =>
        {
            options.AddPolicy(PolicyName, policy =>
                policy.RequireAuthenticatedUser().RequireClaim("sub"));
            options.AddPolicy(PlatformHostReadPolicyName, policy =>
                policy.RequireAuthenticatedUser()
                    .RequireClaim("sub")
                    .RequireClaim(PlatformHostReadClaim, "true"));
        });
        services.AddSingleton(new AuthenticationConfigurationStatus(true));
        return services;
    }
}
