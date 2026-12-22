using System.Data.Common;
using System.Security.Claims;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using SocksDeck.Api.Operations;

namespace SocksDeck.Api.Security;

public sealed record LocalOwnerBootstrapRequest(
    string Email, string Password, string TenantSlug, string TenantDisplayName);
public sealed record LocalLoginRequest(string Email, string Password);

public static class LocalAuthenticationEndpoints
{
    public static WebApplication MapLocalAuthenticationEndpoints(this WebApplication app)
    {
        if (!app.Services.GetRequiredService<PostgresPersistenceStatus>().Configured)
            return app;

        app.MapGet("/api/v1/auth/csrf", (HttpContext context, IAntiforgery antiforgery) =>
        {
            context.Response.Headers["Cache-Control"] = "no-store";
            context.Response.Headers["Pragma"] = "no-cache";
            var tokens = antiforgery.GetAndStoreTokens(context);
            return Results.Ok(new { requestToken = tokens.RequestToken });
        })
        .AllowAnonymous()
        .WithName("GetLocalAuthenticationCsrfToken").WithTags("Authentication");

        app.MapGet("/api/v1/auth/bootstrap/status", async (
            LocalAuthenticationService authentication,
            HttpContext context,
            CancellationToken cancellationToken) =>
        {
            context.Response.Headers["Cache-Control"] = "no-store";
            context.Response.Headers["Pragma"] = "no-cache";
            try
            {
                return Results.Ok(new { bootstrapRequired = await authentication.IsBootstrapAvailableAsync(cancellationToken) });
            }
            catch (DbException)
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
        .WithName("GetLocalOwnerBootstrapStatus").WithTags("Authentication");

        app.MapPost("/api/v1/auth/bootstrap", async (
            LocalOwnerBootstrapRequest request,
            LocalAuthenticationService authentication,
            HttpContext context,
            IAntiforgery antiforgery,
            CancellationToken cancellationToken) =>
        {
            context.Response.Headers["Cache-Control"] = "no-store";
            if (!HasSameOrigin(context))
                return Results.StatusCode(StatusCodes.Status403Forbidden);
            if (!await ValidateCsrfAsync(context, antiforgery))
                return Results.BadRequest(new { error = "csrf_validation_failed" });

            try
            {
                var result = await authentication.BootstrapOwnerAsync(
                    request.Email, request.Password, request.TenantSlug,
                    request.TenantDisplayName, cancellationToken);
                await SignInAsync(context, result.AccountId, result.Issuer,
                    result.AccountId.ToString("D"), result.SecurityStamp, request.Email);
                return Results.Ok(new
                {
                    initialized = true,
                    installationId = result.InstallationId,
                    accountId = result.AccountId
                });
            }
            catch (LocalOwnerBootstrapCompletedException)
            {
                return Results.Conflict(new { error = "bootstrap_already_completed" });
            }
            catch (LocalOwnerBootstrapConflictException)
            {
                return Results.Conflict(new { error = "bootstrap_conflict" });
            }
            catch (ArgumentException exception)
            {
                return Results.BadRequest(new { error = exception.Message });
            }
            catch (DbException)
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
        .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(16 * 1024))
        .WithName("BootstrapLocalOwner").WithTags("Authentication");

        app.MapPost("/api/v1/auth/login", async (
            LocalLoginRequest request,
            LocalAuthenticationService authentication,
            HttpContext context,
            IAntiforgery antiforgery,
            CancellationToken cancellationToken) =>
        {
            context.Response.Headers["Cache-Control"] = "no-store";
            if (!HasSameOrigin(context))
                return Results.StatusCode(StatusCodes.Status403Forbidden);
            if (!await ValidateCsrfAsync(context, antiforgery))
                return Results.BadRequest(new { error = "csrf_validation_failed" });

            try
            {
                var identity = await authentication.AuthenticateAsync(
                    request.Email, request.Password, cancellationToken);
                if (identity is null)
                    return Results.Json(new { error = "invalid_credentials" },
                        statusCode: StatusCodes.Status401Unauthorized);

                await SignInAsync(context, identity.AccountId, identity.Issuer,
                    identity.Subject, identity.SecurityStamp, request.Email);
                return Results.Ok(new { authenticated = true });
            }
            catch (DbException)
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
        .WithName("LoginLocalAccount").WithTags("Authentication");

        app.MapPost("/api/v1/auth/logout", async (HttpContext context) =>
        {
            await context.SignOutAsync(SocksDeckAuthenticationExtensions.LocalCookieScheme);
            context.Response.Headers["Cache-Control"] = "no-store";
            return Results.NoContent();
        })
        .RequireAuthorization()
        .WithName("LogoutLocalAccount").WithTags("Authentication");

        app.MapGet("/api/v1/auth/session", (ClaimsPrincipal principal) =>
        {
            var issuer = principal.FindFirst("iss")?.Value;
            var subject = principal.FindFirst("sub")?.Value;
            var email = principal.FindFirst(ClaimTypes.Email)?.Value;
            if (string.IsNullOrWhiteSpace(issuer) || string.IsNullOrWhiteSpace(subject))
                return Results.Unauthorized();
            return Results.Ok(new { authenticated = true, email, subject });
        })
        .RequireAuthorization()
        .WithName("GetLocalAuthenticationSession").WithTags("Authentication");

        return app;
    }

    public static WebApplication UseLocalAuthenticationCsrfProtection(this WebApplication app)
    {
        app.Use(async (context, next) =>
        {
            var method = context.Request.Method;
            var isUnsafeMethod = !HttpMethods.IsGet(method) &&
                !HttpMethods.IsHead(method) &&
                !HttpMethods.IsOptions(method) &&
                !HttpMethods.IsTrace(method);
            var usesBearer = context.Request.Headers.Authorization
                .ToString().StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase);
            var hasLocalCookie = context.Request.Cookies.ContainsKey(
                SocksDeckAuthenticationExtensions.LocalCookieName);

            if (isUnsafeMethod && hasLocalCookie && !usesBearer)
            {
                if (!HasSameOrigin(context))
                {
                    context.Response.StatusCode = StatusCodes.Status403Forbidden;
                    return;
                }

                try
                {
                    await context.RequestServices.GetRequiredService<IAntiforgery>()
                        .ValidateRequestAsync(context);
                }
                catch (AntiforgeryValidationException)
                {
                    context.Response.StatusCode = StatusCodes.Status400BadRequest;
                    await context.Response.WriteAsJsonAsync(
                        new { error = "csrf_validation_failed" }, context.RequestAborted);
                    return;
                }
            }

            await next(context);
        });
        return app;
    }

    private static async Task<bool> ValidateCsrfAsync(
        HttpContext context, IAntiforgery antiforgery)
    {
        try
        {
            await antiforgery.ValidateRequestAsync(context);
            return true;
        }
        catch (AntiforgeryValidationException)
        {
            return false;
        }
    }

    private static bool HasSameOrigin(HttpContext context)
    {
        var origin = context.Request.Headers.Origin.ToString();
        if (!Uri.TryCreate(origin, UriKind.Absolute, out var originUri) ||
            !string.IsNullOrEmpty(originUri.UserInfo) ||
            !string.IsNullOrEmpty(originUri.Query) ||
            !string.IsNullOrEmpty(originUri.Fragment) ||
            originUri.AbsolutePath != "/")
            return false;

        return string.Equals(originUri.Scheme, context.Request.Scheme, StringComparison.OrdinalIgnoreCase) &&
            string.Equals(originUri.Authority, context.Request.Host.Value, StringComparison.OrdinalIgnoreCase);
    }

    private static async Task SignInAsync(
        HttpContext context, Guid accountId, string issuer, string subject,
        Guid securityStamp, string email)
    {
        var claims = new List<Claim>
        {
            new("iss", issuer),
            new("sub", subject),
            new("socksdeck:account_id", accountId.ToString("D")),
            new("socksdeck:security_stamp", securityStamp.ToString("D")),
            new("name", "SocksDeck Administrator")
        };
        if (LocalAuthenticationInputValidator.TryNormalizeEmail(email, out var normalizedEmail))
            claims.Add(new Claim(ClaimTypes.Email, normalizedEmail));

        var identity = new ClaimsIdentity(claims,
            SocksDeckAuthenticationExtensions.LocalCookieScheme,
            "name", ClaimTypes.Role);
        var principal = new ClaimsPrincipal(identity);
        await context.SignInAsync(
            SocksDeckAuthenticationExtensions.LocalCookieScheme,
            principal,
            new AuthenticationProperties
            {
                IsPersistent = false,
                AllowRefresh = true,
                IssuedUtc = DateTimeOffset.UtcNow,
                ExpiresUtc = DateTimeOffset.UtcNow.AddHours(8)
            });
    }
}
