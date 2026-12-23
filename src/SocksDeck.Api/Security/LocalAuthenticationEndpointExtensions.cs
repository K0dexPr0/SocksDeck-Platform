using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.Authentication.Cookies;

namespace SocksDeck.Api.Security;

public sealed record LocalOwnerBootstrapHttpRequest(
    string Email, string Password, string TenantSlug, string TenantDisplayName);

public sealed record LocalLoginHttpRequest(string Email, string Password);

public static class LocalAuthenticationEndpointExtensions
{
    public static void MapLocalAuthenticationEndpoints(this WebApplication app)
    {
        var group = app.MapGroup("/api/v1/local-auth").WithTags("Local Authentication");

        group.MapGet("/status", async (
            LocalAuthenticationService authentication,
            CancellationToken cancellationToken) =>
        {
            var bootstrapRequired = await authentication.IsBootstrapAvailableAsync(cancellationToken);
            return Results.Ok(new { enabled = true, bootstrapRequired });
        }).AllowAnonymous().WithName("GetLocalAuthenticationStatus");

        group.MapGet("/csrf", (IAntiforgery antiforgery, HttpContext context) =>
        {
            context.Response.Headers["Cache-Control"] = "no-store";
            context.Response.Headers["Pragma"] = "no-cache";
            var tokens = antiforgery.GetAndStoreTokens(context);
            return Results.Ok(new { requestToken = tokens.RequestToken });
        }).AllowAnonymous().WithName("GetLocalAuthenticationCsrfToken");

        group.MapPost("/bootstrap", async (
            LocalOwnerBootstrapHttpRequest request,
            LocalAuthenticationService authentication,
            HttpContext context,
            CancellationToken cancellationToken) =>
        {
            if (!IsSameOriginJsonRequest(context))
                return Results.StatusCode(StatusCodes.Status403Forbidden);

            try
            {
                var owner = await authentication.BootstrapOwnerAsync(
                    request.Email, request.Password, request.TenantSlug,
                    request.TenantDisplayName, cancellationToken);
                var claims = CreateLocalClaims(owner.AccountId, owner.Issuer,
                    request.Email.Trim().ToLowerInvariant(), owner.SecurityStamp);
                await IssueCookieAsync(context, claims);
                context.Response.Headers["Cache-Control"] = "no-store";
                return Results.Ok(new { authenticated = true, bootstrapCompleted = true });
            }
            catch (LocalOwnerBootstrapCompletedException)
            {
                return Results.Conflict(new { error = "local_bootstrap_already_completed" });
            }
            catch (LocalOwnerBootstrapConflictException)
            {
                return Results.Conflict(new { error = "local_bootstrap_conflict" });
            }
            catch (ArgumentException)
            {
                return Results.BadRequest(new { error = "invalid_local_bootstrap_request" });
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "local_authentication_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "local_authentication_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .AllowAnonymous()
        .RequireRateLimiting("local-auth")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(8 * 1024))
        .WithName("BootstrapLocalOwner");

        group.MapPost("/login", async (
            LocalLoginHttpRequest request,
            LocalAuthenticationService authentication,
            HttpContext context,
            CancellationToken cancellationToken) =>
        {
            if (!IsSameOriginJsonRequest(context))
                return Results.StatusCode(StatusCodes.Status403Forbidden);

            try
            {
                var identity = await authentication.AuthenticateAsync(
                    request.Email, request.Password, cancellationToken);
                if (identity is null)
                    return Results.Json(new { error = "invalid_credentials" },
                        statusCode: StatusCodes.Status401Unauthorized);

                var claims = CreateLocalClaims(identity.AccountId, identity.Issuer,
                    request.Email.Trim().ToLowerInvariant(), identity.SecurityStamp);
                await IssueCookieAsync(context, claims);
                context.Response.Headers["Cache-Control"] = "no-store";
                return Results.Ok(new { authenticated = true });
            }
            catch (System.Data.Common.DbException)
            {
                return Results.Json(new { error = "local_authentication_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                return Results.Json(new { error = "local_authentication_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .AllowAnonymous()
        .RequireRateLimiting("local-auth")
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(8 * 1024))
        .WithName("LoginLocalAccount");

        group.MapGet("/session", (ClaimsPrincipal principal) =>
        {
            var accountId = principal.FindFirst(SocksDeckAuthenticationExtensions.LocalAccountIdClaim)?.Value;
            var email = principal.FindFirst(ClaimTypes.Email)?.Value;
            return Results.Ok(new
            {
                authenticated = true,
                accountId,
                email,
                name = email
            });
        })
        .RequireAuthorization()
        .WithName("GetLocalSession");

        group.MapPost("/logout", async (
            ClaimsPrincipal principal,
            LocalAuthenticationService authentication,
            HttpContext context,
            CancellationToken cancellationToken) =>
        {
            var accountIdText = principal.FindFirst(
                SocksDeckAuthenticationExtensions.LocalAccountIdClaim)?.Value;
            if (!Guid.TryParse(accountIdText, out var accountId))
                return Results.Unauthorized();

            try
            {
                await authentication.RevokeAllSessionsAsync(accountId, cancellationToken);
                await context.SignOutAsync(SocksDeckAuthenticationExtensions.LocalCookieScheme);
                context.Response.Headers["Cache-Control"] = "no-store";
                return Results.NoContent();
            }
            catch (System.Data.Common.DbException)
            {
                await context.SignOutAsync(SocksDeckAuthenticationExtensions.LocalCookieScheme);
                return Results.Json(new { error = "local_authentication_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
            catch (TimeoutException)
            {
                await context.SignOutAsync(SocksDeckAuthenticationExtensions.LocalCookieScheme);
                return Results.Json(new { error = "local_authentication_unavailable" },
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }
        })
        .RequireAuthorization()
        .WithName("LogoutLocalAccount");
    }

    private static bool IsSameOriginJsonRequest(HttpContext context)
    {
        var origin = context.Request.Headers["Origin"].ToString();
        var expectedOrigin = $"{context.Request.Scheme}://{context.Request.Host}";
        if (!string.Equals(origin, expectedOrigin, StringComparison.OrdinalIgnoreCase))
            return false;

        var fetchSite = context.Request.Headers["Sec-Fetch-Site"].ToString();
        if (!string.IsNullOrEmpty(fetchSite) &&
            !string.Equals(fetchSite, "same-origin", StringComparison.OrdinalIgnoreCase))
            return false;

        var mediaType = context.Request.ContentType?.Split(';', 2)[0].Trim();
        return string.Equals(mediaType, "application/json", StringComparison.OrdinalIgnoreCase);
    }

    private static ClaimsIdentity CreateLocalClaims(
        Guid accountId, string issuer, string email, Guid securityStamp)
    {
        return new ClaimsIdentity(
        [
            new Claim("iss", issuer),
            new Claim("sub", accountId.ToString("D")),
            new Claim(SocksDeckAuthenticationExtensions.LocalAccountIdClaim, accountId.ToString("D")),
            new Claim(SocksDeckAuthenticationExtensions.LocalSecurityStampClaim, securityStamp.ToString("D")),
            new Claim(SocksDeckAuthenticationExtensions.LocalSessionStartedClaim, DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString(System.Globalization.CultureInfo.InvariantCulture)),
            new Claim(ClaimTypes.NameIdentifier, accountId.ToString("D")),
            new Claim(ClaimTypes.Email, email),
            new Claim(ClaimTypes.Name, email),
            new Claim(SocksDeckAuthenticationExtensions.PlatformHostReadClaim, "true"),
            new Claim(SocksDeckAuthenticationExtensions.PlatformHostServicesReadClaim, "true"),
            new Claim(SocksDeckAuthenticationExtensions.PlatformHostServicesManageClaim, "true")
        ], SocksDeckAuthenticationExtensions.LocalCookieScheme);
    }

    private static Task IssueCookieAsync(HttpContext context, ClaimsIdentity identity)
    {
        var principal = new ClaimsPrincipal(identity);
        var properties = new AuthenticationProperties
        {
            IsPersistent = true,
            AllowRefresh = true,
            IssuedUtc = DateTimeOffset.UtcNow,
            ExpiresUtc = DateTimeOffset.UtcNow.AddHours(8)
        };
        return context.SignInAsync(
            SocksDeckAuthenticationExtensions.LocalCookieScheme, principal, properties);
    }
}
