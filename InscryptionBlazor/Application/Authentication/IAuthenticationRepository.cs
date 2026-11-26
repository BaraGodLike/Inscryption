using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Authentication;

public interface IAuthenticationRepository
{
    Task<int> RegisterAsync(string nickname, string passwordHash, byte[] tokenHash, DateTime expiry);
    Task<StoredCredentials?> FindCredentialsAsync(string nickname);
    Task CreateSessionAsync(int userId, byte[] tokenHash, DateTime expiry);
    Task<(int UserId, string Nickname)?> RotateSessionAsync(byte[] oldHash, byte[] newHash, DateTime expiry);
    Task RevokeSessionAsync(byte[] tokenHash);
}

public sealed class NicknameTakenException : Exception { }
