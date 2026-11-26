using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;

namespace InscryptionBlazor.Client.Services;

public sealed record ProfileDto(string Nickname, int Rating, int MaxRating);
public sealed record GameDto(int GameId, string OpponentNickname, int CurrentStage);
public sealed record RankingDto(long Rank, int UserId, string Nickname, int Rating);
public sealed record LobbyDto(int HostId, string HostNickname, int HostRating, int? DrawSeconds, int? PlaySeconds);
public sealed record CollectionCardDto(int InstanceId, string Name, int Damage, short Hp, short Cost, string CostType, string? Ability, string? ArtPath);
public sealed record DashboardDto(ProfileDto Profile, GameDto[] Games, RankingDto[] Rankings, LobbyDto[] Lobbies);

public sealed class DashboardClient(HttpClient http, AuthClient auth)
{
    public Task<DashboardDto?> GetAsync() => GetAsync<DashboardDto>("api/dashboard");
    public Task<CollectionCardDto[]?> GetCollectionAsync() => GetAsync<CollectionCardDto[]>("api/dashboard/collection");

    private async Task<T?> GetAsync<T>(string path)
    {
        using var first = await SendAsync(path);
        if (first.StatusCode != HttpStatusCode.Unauthorized)
        {
            first.EnsureSuccessStatusCode();
            return await first.Content.ReadFromJsonAsync<T>();
        }
        auth.ForgetAccessToken();
        if (!await auth.RestoreAsync()) return default;
        using var retry = await SendAsync(path);
        retry.EnsureSuccessStatusCode();
        return await retry.Content.ReadFromJsonAsync<T>();
    }

    private async Task<HttpResponseMessage> SendAsync(string path)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", auth.AccessToken);
        return await http.SendAsync(request);
    }
}
