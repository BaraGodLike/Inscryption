using System.Security.Claims;
using InscryptionBlazor.Application.Lobbies;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using InscryptionBlazor.Infrastructure.Realtime;

namespace InscryptionBlazor.Controllers;

[ApiController]
[Authorize]
[Route("api/lobby")]
public sealed class LobbyController(LobbyService lobbies, IHubContext<LobbyHub> hub, ILogger<LobbyController> logger) : ControllerBase
{
    public sealed record CreateLobby(int? DrawSeconds, int? PlaySeconds, bool IsPrivate = false);
    public sealed record Invitation(string? Token);
    public sealed record SetReady(bool Ready);
    private int? UserId => int.TryParse(User.FindFirstValue(ClaimTypes.NameIdentifier), out var id) ? id : null;

    [HttpGet]
    public async Task<IActionResult> Get() => UserId is int id ? Ok(await lobbies.GetMineAsync(id)) : Unauthorized();

    [HttpPost]
    public async Task<IActionResult> Create(CreateLobby request)
    {
        if (UserId is not int id) return Unauthorized();
        try { await lobbies.CreateAsync(id, request.IsPrivate, request.DrawSeconds, request.PlaySeconds); await NotifyChanged(); return NoContent(); }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("invite")]
    public async Task<IActionResult> Invite()
    {
        if (UserId is not int id) return Unauthorized();
        try { return Ok(new { token = await lobbies.CreateInvitationAsync(id) }); }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("join-invite")]
    public async Task<IActionResult> JoinInvite(Invitation invitation)
    {
        if (UserId is not int id) return Unauthorized();
        try { await lobbies.JoinInvitedAsync(id, invitation.Token ?? ""); await NotifyChanged(); return NoContent(); }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("{hostId:int}/settings")]
    public async Task<IActionResult> Settings(int hostId, CreateLobby request)
    {
        if (UserId is not int id) return Unauthorized();
        try { await lobbies.UpdateSettingsAsync(id, hostId, request.IsPrivate, request.DrawSeconds, request.PlaySeconds); await NotifyChanged(); return NoContent(); }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("{hostId:int}/kick")]
    public async Task<IActionResult> Kick(int hostId)
    {
        if (UserId is not int id) return Unauthorized();
        try { await lobbies.KickGuestAsync(id, hostId); await NotifyChanged(); return NoContent(); }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("{hostId:int}/join")]
    public async Task<IActionResult> Join(int hostId)
    {
        if (UserId is not int id) return Unauthorized();
        try { await lobbies.JoinPublicAsync(id, hostId); await NotifyChanged(); return NoContent(); }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("{hostId:int}/leave")]
    public async Task<IActionResult> Leave(int hostId)
    {
        if (UserId is not int id) return Unauthorized();
        try { await lobbies.LeaveAsync(id, hostId); await NotifyChanged(); return NoContent(); }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    [HttpPost("{hostId:int}/ready")]
    public async Task<IActionResult> Ready(int hostId, SetReady request)
    {
        if (UserId is not int id) return Unauthorized();
        try
        {
            var result = await lobbies.SetReadyAsync(id, hostId, request.Ready);
            if (result.GameId is int gameId && result.HostId is int host && result.GuestId is int guest)
            {
                try { await hub.Clients.Groups(LobbyHub.UserGroup(host), LobbyHub.UserGroup(guest)).SendAsync("GameStarted", gameId); }
                catch (Exception ex) { logger.LogWarning(ex, "Could not notify participants of game {GameId}", gameId); }
                await NotifyChanged();
            }
            else if ((result.HostId == id ? result.GuestId : result.HostId) is int opponentId)
            {
                try { await hub.Clients.Group(LobbyHub.UserGroup(opponentId)).SendAsync("LobbyReadyChanged"); }
                catch (Exception ex) { logger.LogWarning(ex, "Could not notify the other participant of readiness in lobby {HostId}", hostId); }
            }
            return Ok(new { result.GameId });
        }
        catch (LobbyOperationException ex) { return Conflict(new { error = ex.Code }); }
    }

    private async Task NotifyChanged()
    {
        try { await hub.Clients.All.SendAsync("LobbyChanged"); }
        catch (Exception ex) { logger.LogWarning(ex, "Could not send lobby change notification"); }
    }
}
