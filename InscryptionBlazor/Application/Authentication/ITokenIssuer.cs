namespace InscryptionBlazor.Application.Authentication;

public interface ITokenIssuer
{
    IssuedAccessToken IssueAccessToken(int userId, string nickname);
}

public sealed record IssuedAccessToken(string Value, DateTime ExpiresAt);
