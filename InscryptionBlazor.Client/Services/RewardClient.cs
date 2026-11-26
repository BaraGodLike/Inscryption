using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;

namespace InscryptionBlazor.Client.Services;

public sealed record RewardOptionDto(int? InstanceId, GameCardDto Card);
public sealed record RewardDto(int Id, int Rating, string Kind, RewardOptionDto[] Options);
public sealed class RewardException(string code) : Exception(code);

public sealed class RewardClient(HttpClient http, AuthClient auth)
{
    private sealed record Availability(bool Available);
    private sealed record ApiError(string Error);

    public async Task<bool> IsAvailableAsync()
    {
        using var response = await SendAsync(HttpMethod.Get, "api/rewards/availability");
        return (await response.Content.ReadFromJsonAsync<Availability>())?.Available == true;
    }

    public async Task<RewardDto?> GetNextAsync()
    {
        using var response = await SendAsync(HttpMethod.Get, "api/rewards");
        return response.StatusCode == HttpStatusCode.NoContent ? null : await response.Content.ReadFromJsonAsync<RewardDto>();
    }

    public async Task ClaimAsync(int id, int? selectedId)
    {
        using var response = await SendAsync(HttpMethod.Post, $"api/rewards/{id}/claim", new { selectedId });
    }

    private async Task<HttpResponseMessage> SendAsync(HttpMethod method, string path, object? body = null)
    {
        using var request = new HttpRequestMessage(method, path);
        if (await auth.RestoreAsync())
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", auth.AccessToken);
        if (body is not null)
            request.Content = JsonContent.Create(body);

        var response = await http.SendAsync(request);
        try
        {
            if (response.StatusCode == HttpStatusCode.Conflict)
                throw new RewardException((await response.Content.ReadFromJsonAsync<ApiError>())?.Error ?? "REWARD_ERROR");
            return response.EnsureSuccessStatusCode();
        }
        catch
        {
            response.Dispose();
            throw;
        }
    }
}
