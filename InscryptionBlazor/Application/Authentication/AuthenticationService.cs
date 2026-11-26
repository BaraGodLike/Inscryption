using System.Security.Cryptography;
using System.Text;
using InscryptionBlazor.Model;
using Microsoft.AspNetCore.Identity;

namespace InscryptionBlazor.Application.Authentication;

public sealed class AuthenticationService(IAuthenticationRepository repository, IPasswordHasher<string> passwords, ITokenIssuer tokens)
{
    private static readonly TimeSpan RefreshLifetime = TimeSpan.FromDays(30);

    public static bool ValidCredentials(string? nickname, string? password) => nickname is not null && password is not null
        && nickname.Trim().Length is >= 1 and <= 16 && password.Length is >= 1 and <= 1024;

    public async Task<AuthenticatedSession> RegisterAsync(string nickname, string password)
    {
        nickname = nickname.Trim();
        var refreshToken = NewRefreshToken();
        var expiry = DateTime.UtcNow.Add(RefreshLifetime);
        var userId = await repository.RegisterAsync(nickname, passwords.HashPassword(nickname, password), Hash(refreshToken), expiry);
        return Session(userId, nickname, refreshToken, expiry);
    }

    public async Task<AuthenticatedSession?> LoginAsync(string nickname, string password)
    {
        nickname = nickname.Trim();
        var user = await repository.FindCredentialsAsync(nickname);
        if (user is null || passwords.VerifyHashedPassword(nickname, user.PasswordHash, password) == PasswordVerificationResult.Failed)
            return null;
        var refreshToken = NewRefreshToken();
        var expiry = DateTime.UtcNow.Add(RefreshLifetime);
        await repository.CreateSessionAsync(user.UserId, Hash(refreshToken), expiry);
        return Session(user.UserId, nickname, refreshToken, expiry);
    }

    public async Task<AuthenticatedSession?> RefreshAsync(string oldToken)
    {
        var refreshToken = NewRefreshToken();
        var expiry = DateTime.UtcNow.Add(RefreshLifetime);
        var user = await repository.RotateSessionAsync(Hash(oldToken), Hash(refreshToken), expiry);
        return user is null ? null : Session(user.Value.UserId, user.Value.Nickname, refreshToken, expiry);
    }

    public Task LogoutAsync(string refreshToken) => repository.RevokeSessionAsync(Hash(refreshToken));
    private AuthenticatedSession Session(int id, string nickname, string refreshToken, DateTime expiry)
    {
        var access = tokens.IssueAccessToken(id, nickname);
        return new(access.Value, access.ExpiresAt, refreshToken, expiry);
    }
    private static string NewRefreshToken() => Convert.ToBase64String(RandomNumberGenerator.GetBytes(32));
    private static byte[] Hash(string token) => SHA256.HashData(Encoding.UTF8.GetBytes(token));
}
