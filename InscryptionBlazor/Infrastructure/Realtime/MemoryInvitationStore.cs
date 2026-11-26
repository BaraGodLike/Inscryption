using System.Security.Cryptography;
using System.Text;
using InscryptionBlazor.Application.Lobbies;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.Extensions.Caching.Memory;

namespace InscryptionBlazor.Infrastructure.Realtime;

public sealed class MemoryInvitationStore(IMemoryCache cache) : IInvitationStore
{
    public string Create(InvitationTarget target)
    {
        var token = WebEncoders.Base64UrlEncode(RandomNumberGenerator.GetBytes(32));
        cache.Set(Key(token), target, TimeSpan.FromMinutes(10));
        return token;
    }
    public InvitationTarget? Find(string token) => token.Length == 43 && cache.TryGetValue(Key(token), out InvitationTarget? target) ? target : null;
    private static string Key(string token) => "lobby-invite:" + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));
}
