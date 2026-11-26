namespace InscryptionBlazor.Model;

public sealed record StoredCredentials(int UserId, string PasswordHash);
public sealed record AuthenticatedSession(string AccessToken, DateTime AccessExpiresAt, string RefreshToken, DateTime RefreshExpiresAt);
