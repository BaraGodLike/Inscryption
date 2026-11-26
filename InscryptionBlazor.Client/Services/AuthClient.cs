using System.Net;
using System.Net.Http.Json;

namespace InscryptionBlazor.Client.Services;

public sealed class AuthClient(HttpClient http)
{
    private readonly SemaphoreSlim refreshLock = new(1, 1);
    private DateTimeOffset accessExpiresAt;
    public string? AccessToken { get; private set; }
    public void ForgetAccessToken() => AccessToken = null;
    private sealed record AccessResponse(string AccessToken, DateTimeOffset AccessExpiresAt);

    public async Task<HttpStatusCode> SignInAsync(string nickname, string password, bool register)
    {
        using var response = await http.PostAsJsonAsync(register ? "api/auth/register" : "api/auth/login", new { nickname, password });
        if (response.IsSuccessStatusCode)
            await ReadAccessAsync(response);
        return response.StatusCode;
    }

    public async Task<bool> RestoreAsync()
    {
        await refreshLock.WaitAsync();
        try
        {
            if (AccessToken is not null && accessExpiresAt > DateTimeOffset.UtcNow.AddSeconds(15)) return true;
            using var response = await http.PostAsync("api/auth/refresh", null);
            if (response.StatusCode == HttpStatusCode.Unauthorized)
            {
                AccessToken = null;
                return false;
            }
            response.EnsureSuccessStatusCode();
            await ReadAccessAsync(response);
            return AccessToken is not null;
        }
        finally { refreshLock.Release(); }
    }

    public async Task SignOutAsync()
    {
        await refreshLock.WaitAsync();
        try
        {
            using var response = await http.PostAsync("api/auth/logout", null);
            response.EnsureSuccessStatusCode();
            AccessToken = null;
        }
        finally { refreshLock.Release(); }
    }

    private async Task ReadAccessAsync(HttpResponseMessage response)
    {
        var access = await response.Content.ReadFromJsonAsync<AccessResponse>();
        AccessToken = access?.AccessToken;
        accessExpiresAt = access?.AccessExpiresAt ?? default;
    }
}
