using System.Security.Claims;
using InscryptionBlazor.Application.Games;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using InscryptionBlazor.Infrastructure.Realtime;

namespace InscryptionBlazor.Controllers;

[ApiController]
[Authorize]
[Route("api/games")]
public sealed class GameController(GameViewService games, GameCommandService commands, IHubContext<LobbyHub> hub, ILogger<GameController> logger) : ControllerBase
{
    public sealed record PlayCard(int HandCardId, int Column, int[]? Sacrifices);
    public sealed record DrawCard(int Stage, string Deck);
    public sealed record FinishPlay(int Stage);
    [HttpGet("{gameId:int}")]
    public async Task<IActionResult> Get(int gameId)
    {
        if (!int.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var userId)) return Unauthorized();
        try
        {
            var view = await games.GetForUserAsync(gameId, userId);
            return view is null ? NotFound() : Ok(view);
        }
        catch (GameAccessDeniedException) { return Forbid(); }
    }

    [HttpPost("{gameId:int}/play")]
    public Task<IActionResult> Play(int gameId, PlayCard request) =>
        ChangeTurn(gameId, userId => commands.PlayCardAsync(gameId, userId, request.HandCardId, request.Column, request.Sacrifices ?? []));

    [HttpPost("{gameId:int}/draw")]
    public Task<IActionResult> Draw(int gameId, DrawCard request) =>
        ChangeTurn(gameId, userId => commands.DrawAsync(gameId, userId, request.Stage, request.Deck));

    [HttpPost("{gameId:int}/finish")]
    public Task<IActionResult> Finish(int gameId, FinishPlay request) =>
        ChangeTurnWithResult(gameId, userId => commands.FinishAsync(gameId, userId, request.Stage));

    private Task<IActionResult> ChangeTurn(int gameId, Func<int, Task> command) =>
        ChangeTurnWithResult(gameId, async userId =>
        {
            await command(userId);
            return null;
        });

    private async Task<IActionResult> ChangeTurnWithResult(int gameId, Func<int, Task<BattleResult?>> command)
    {
        if (!int.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var userId)) return Unauthorized();
        try
        {
            var view = await games.GetForUserAsync(gameId, userId);
            if (view is null) return NotFound();
            var result = await command(userId);
            var participants = hub.Clients.Groups(LobbyHub.UserGroup(view.Me.UserId), LobbyHub.UserGroup(view.Opponent.UserId));
            try
            {
                if (result is null) await participants.SendAsync("GameChanged", gameId);
                else await participants.SendAsync("GameEnded", gameId, result.WinnerUserId, result.WinnerDelta, result.LoserDelta);
            }
            catch (Exception ex) { logger.LogWarning(ex, "Could not notify participants of game {GameId}", gameId); }
            return result is null ? NoContent() : Ok(result);
        }
        catch (GameAccessDeniedException) { return Forbid(); }
        catch (GameCommandException ex) when (ex.Code == "GAME_NOT_FOUND") { return NotFound(); }
        catch (GameCommandException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("{gameId:int}/surrender")]
    public async Task<IActionResult> Surrender(int gameId)
    {
        if (!int.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var userId)) return Unauthorized();
        try
        {
            var view = await games.GetForUserAsync(gameId, userId);
            if (view is null) return NotFound();
            var result = await commands.SurrenderAsync(gameId, userId);
            try { await hub.Clients.Groups(LobbyHub.UserGroup(view.Me.UserId), LobbyHub.UserGroup(view.Opponent.UserId)).SendAsync("GameEnded", gameId, result.WinnerUserId, result.WinnerDelta, result.LoserDelta); }
            catch (Exception ex) { logger.LogWarning(ex, "Could not notify participants of game {GameId} ending", gameId); }
            return Ok(result);
        }
        catch (GameAccessDeniedException) { return Forbid(); }
        catch (GameCommandException ex) when (ex.Code == "GAME_NOT_FOUND") { return NotFound(); }
        catch (GameCommandException ex) { return Conflict(new { error = ex.Code }); }
    }
}
