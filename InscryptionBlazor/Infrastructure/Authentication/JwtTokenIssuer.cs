using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using InscryptionBlazor.Application.Authentication;
using Microsoft.IdentityModel.Tokens;

namespace InscryptionBlazor.Infrastructure.Authentication;

public sealed class JwtTokenIssuer(IConfiguration configuration) : ITokenIssuer
{
    public IssuedAccessToken IssueAccessToken(int userId, string nickname)
    {
        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(configuration["Jwt:SigningKey"]!));
        var token = new JwtSecurityToken(claims: [new Claim(JwtRegisteredClaimNames.Sub, userId.ToString()), new Claim(JwtRegisteredClaimNames.UniqueName, nickname)],
            expires: DateTime.UtcNow.AddMinutes(15), signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256));
        return new IssuedAccessToken(new JwtSecurityTokenHandler().WriteToken(token), token.ValidTo);
    }
}
