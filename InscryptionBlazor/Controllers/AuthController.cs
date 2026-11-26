using InscryptionBlazor.Application.Authentication;
using InscryptionBlazor.Model;
using Microsoft.AspNetCore.Mvc;

namespace InscryptionBlazor.Controllers;

[ApiController]
[Route("api/auth")]
public sealed class AuthController(AuthenticationService authentication) : ControllerBase
{
    private const string RefreshCookie = "inscryption_refresh";
    public sealed record Credentials(string? Nickname, string? Password);

    [HttpPost("register")]
    public async Task<IActionResult> Register(Credentials request)
    {
        if (!AuthenticationService.ValidCredentials(request.Nickname, request.Password)) return BadRequest(new { error = "Invalid nickname or password." });
        try { return Complete(await authentication.RegisterAsync(request.Nickname!, request.Password!)); }
        catch (NicknameTakenException) { return Conflict(new { error = "Nickname already exists." }); }
    }

    [HttpPost("login")]
    public async Task<IActionResult> Login(Credentials request)
    {
        if (!AuthenticationService.ValidCredentials(request.Nickname, request.Password)) return Unauthorized(new { error = "Invalid credentials." });
        var session = await authentication.LoginAsync(request.Nickname!, request.Password!);
        return session is null ? Unauthorized(new { error = "Invalid credentials." }) : Complete(session);
    }

    [HttpPost("refresh")]
    public async Task<IActionResult> Refresh()
    {
        if (!Request.Cookies.TryGetValue(RefreshCookie, out var token)) return Unauthorized();
        var session = await authentication.RefreshAsync(token);
        if (session is not null) return Complete(session);
        Response.Cookies.Delete(RefreshCookie, CookieOptions());
        return Unauthorized();
    }

    [HttpPost("logout")]
    public async Task<IActionResult> Logout()
    {
        if (Request.Cookies.TryGetValue(RefreshCookie, out var token)) await authentication.LogoutAsync(token);
        Response.Cookies.Delete(RefreshCookie, CookieOptions());
        return NoContent();
    }

    private IActionResult Complete(AuthenticatedSession session)
    {
        var options = CookieOptions();
        options.Expires = session.RefreshExpiresAt;
        Response.Cookies.Append(RefreshCookie, session.RefreshToken, options);
        return Ok(new { accessToken = session.AccessToken, accessExpiresAt = session.AccessExpiresAt });
    }

    private static CookieOptions CookieOptions() => new() { HttpOnly = true, Secure = true, SameSite = SameSiteMode.Strict, Path = "/api/auth" };
}
