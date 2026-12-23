using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;

namespace InscryptionBlazor.Client.Services;

public sealed record GamePlayerDto(int UserId, string Nickname);
public sealed record GameCardDto(int Id, string Name, int Damage, int Hp, int Cost, string CostType, string[] Abilities,
    string? ArtPath, string? RunnerDirection = null);
public sealed record GameBoardCardDto(bool IsMine, int Row, int Column, GameCardDto Card);
public sealed record GameViewDto(int GameId, int CurrentStage, DateTime? EndOfStage, int ScalesPosition,
    GamePlayerDto Me, GamePlayerDto Opponent, bool IsMyTurn, int MyMainDeckCount, int MySquirrelCount, int MyBones,
    GameCardDto[] MyHand, GameBoardCardDto[] Board, bool IsPaused, int? PausedRemainingSeconds);
public sealed record SurrenderResultDto(int WinnerUserId, int WinnerDelta, int LoserDelta);
public sealed record CombatSlotDto(int UserId, int Row, int Column);
public sealed record CombatPieceDto(CombatSlotDto Slot, GameCardDto Card);
public sealed record CombatStepDto(string Kind, CombatSlotDto Source, CombatSlotDto? Target, int Damage,
    int? TargetHp, int? Scales, GameCardDto? Card);
public sealed record CombatReplayDto(Guid Id, int Scales, CombatPieceDto[] Board, CombatStepDto[] Steps,
    DateTime? NextDeadline, SurrenderResultDto? Result);

public sealed class GameClient(HttpClient http, AuthClient auth)
{
    private sealed record GameError(string Error);
    public async Task<GameViewDto?> GetAsync(int gameId)
    {
        using var first = await SendAsync(gameId);
        if (first.StatusCode == HttpStatusCode.Forbidden) throw new UnauthorizedAccessException("Not a participant.");
        if (first.StatusCode == HttpStatusCode.NotFound) return null;
        if (first.StatusCode != HttpStatusCode.Unauthorized)
        {
            first.EnsureSuccessStatusCode();
            return await first.Content.ReadFromJsonAsync<GameViewDto>();
        }
        auth.ForgetAccessToken();
        if (!await auth.RestoreAsync()) throw new HttpRequestException("Session expired.", null, HttpStatusCode.Unauthorized);
        using var retry = await SendAsync(gameId);
        if (retry.StatusCode == HttpStatusCode.Forbidden) throw new UnauthorizedAccessException("Not a participant.");
        if (retry.StatusCode == HttpStatusCode.NotFound) return null;
        retry.EnsureSuccessStatusCode();
        return await retry.Content.ReadFromJsonAsync<GameViewDto>();
    }
    public Task PlayAsync(int gameId, int handCardId, int column, int[] sacrifices) =>
        SendCommandAsync($"api/games/{gameId}/play", new { handCardId, column, sacrifices });

    public Task DrawAsync(int gameId, int stage, string deck) =>
        SendCommandAsync($"api/games/{gameId}/draw", new { stage, deck });

    public Task<CombatReplayDto?> FinishAsync(int gameId, int stage) =>
        SendCommandAsync($"api/games/{gameId}/finish", new { stage, includeReplay = true });

    private async Task<CombatReplayDto?> SendCommandAsync<T>(string path, T body)
    {
        using var first = await SendPostAsync(path, body);
        if (first.StatusCode != HttpStatusCode.Unauthorized) return await ReadCommandResult(first);
        auth.ForgetAccessToken();
        if (!await auth.RestoreAsync()) throw new HttpRequestException("Session expired.", null, HttpStatusCode.Unauthorized);
        using var retry = await SendPostAsync(path, body);
        return await ReadCommandResult(retry);
    }
    private static async Task<CombatReplayDto?> ReadCommandResult(HttpResponseMessage response)
    {
        await EnsurePlaySuccess(response);
        return response.StatusCode == HttpStatusCode.NoContent ? null : await response.Content.ReadFromJsonAsync<CombatReplayDto>();
    }
    private static async Task EnsurePlaySuccess(HttpResponseMessage response)
    {
        if (response.StatusCode == HttpStatusCode.Forbidden) throw new UnauthorizedAccessException("Not a participant.");
        if (response.StatusCode == HttpStatusCode.Conflict)
        {
            var error = await response.Content.ReadFromJsonAsync<GameError>();
            throw new InvalidOperationException(error?.Error ?? "GAME_ERROR");
        }
        response.EnsureSuccessStatusCode();
    }
    public async Task<SurrenderResultDto> SurrenderAsync(int gameId)
    {
        using var first = await SendSurrenderAsync(gameId);
        if (first.StatusCode != HttpStatusCode.Unauthorized)
        {
            await EnsurePlaySuccess(first);
            return (await first.Content.ReadFromJsonAsync<SurrenderResultDto>())!;
        }
        auth.ForgetAccessToken();
        if (!await auth.RestoreAsync()) throw new HttpRequestException("Session expired.", null, HttpStatusCode.Unauthorized);
        using var retry = await SendSurrenderAsync(gameId);
        await EnsurePlaySuccess(retry);
        return (await retry.Content.ReadFromJsonAsync<SurrenderResultDto>())!;
    }
    private async Task<HttpResponseMessage> SendSurrenderAsync(int gameId)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, $"api/games/{gameId}/surrender");
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", auth.AccessToken);
        return await http.SendAsync(request);
    }
    private async Task<HttpResponseMessage> SendPostAsync<T>(string path, T body)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", auth.AccessToken);
        request.Content = JsonContent.Create(body);
        return await http.SendAsync(request);
    }
    private async Task<HttpResponseMessage> SendAsync(int gameId)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, $"api/games/{gameId}");
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", auth.AccessToken);
        return await http.SendAsync(request);
    }
}
