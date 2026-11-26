using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;

namespace InscryptionBlazor.Client.Services;

public sealed record LobbyStateDto(int HostId, string HostNickname, int? GuestId, string? GuestNickname,
    bool IsClosed, int? DrawSeconds, int? PlaySeconds, bool HostReady, bool GuestReady);

public sealed class LobbyClient(HttpClient http, AuthClient auth)
{
    public async Task<LobbyStateDto?> GetAsync()
    {
        using var response = await SendAsync(() => Request(HttpMethod.Get, "api/lobby"));
        response.EnsureSuccessStatusCode();
        return response.StatusCode == HttpStatusCode.NoContent ? null : await response.Content.ReadFromJsonAsync<LobbyStateDto>();
    }
    public Task CreateAsync(bool isPrivate, int? draw, int? play) => PostAsync("api/lobby", () => JsonContent.Create(new { isPrivate, drawSeconds = draw, playSeconds = play }));
    public Task JoinAsync(int hostId) => PostAsync($"api/lobby/{hostId}/join", () => null);
    public Task LeaveAsync(int hostId) => PostAsync($"api/lobby/{hostId}/leave", () => null);
    public Task JoinInvitedAsync(string token) => PostAsync("api/lobby/join-invite", () => JsonContent.Create(new { token }));
    public Task UpdateSettingsAsync(int hostId, bool isPrivate, int? draw, int? play) => PostAsync($"api/lobby/{hostId}/settings", () => JsonContent.Create(new { isPrivate, drawSeconds = draw, playSeconds = play }));
    public Task KickAsync(int hostId) => PostAsync($"api/lobby/{hostId}/kick", () => null);
    public async Task<string> InviteAsync()
    {
        using var response = await SendAsync(() => Request(HttpMethod.Post, "api/lobby/invite"));
        if (response.StatusCode == HttpStatusCode.Conflict)
        {
            var error = await response.Content.ReadFromJsonAsync<LobbyError>();
            throw new InvalidOperationException(error?.Error ?? "LOBBY_ERROR");
        }
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<InvitationResponse>())?.Token ?? throw new HttpRequestException("Invalid invitation response.");
    }
    public async Task<int?> SetReadyAsync(int hostId, bool ready)
    {
        using var response = await SendAsync(() => { var request = Request(HttpMethod.Post, $"api/lobby/{hostId}/ready"); request.Content = JsonContent.Create(new { ready }); return request; });
        if (response.StatusCode == HttpStatusCode.Conflict)
        {
            var error = await response.Content.ReadFromJsonAsync<LobbyError>();
            throw new InvalidOperationException(error?.Error ?? "LOBBY_ERROR");
        }
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<ReadyResponse>())?.GameId;
    }

    private async Task PostAsync(string path, Func<HttpContent?> content)
    {
        using var response = await SendAsync(() => { var request = Request(HttpMethod.Post, path); request.Content = content(); return request; });
        if (response.StatusCode == HttpStatusCode.Conflict)
        {
            var error = await response.Content.ReadFromJsonAsync<LobbyError>();
            throw new InvalidOperationException(error?.Error ?? "LOBBY_ERROR");
        }
        response.EnsureSuccessStatusCode();
    }
    private async Task<HttpResponseMessage> SendAsync(Func<HttpRequestMessage> createRequest)
    {
        using var request = createRequest();
        var response = await http.SendAsync(request);
        if (response.StatusCode != HttpStatusCode.Unauthorized) return response;
        response.Dispose();
        auth.ForgetAccessToken();
        if (!await auth.RestoreAsync()) throw new HttpRequestException("Session expired.", null, HttpStatusCode.Unauthorized);
        using var retry = createRequest();
        return await http.SendAsync(retry);
    }
    private HttpRequestMessage Request(HttpMethod method, string path)
    {
        var request = new HttpRequestMessage(method, path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", auth.AccessToken);
        return request;
    }
    private sealed record LobbyError(string Error);
    private sealed record ReadyResponse(int? GameId);
    private sealed record InvitationResponse(string Token);
}
