using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.SignalR;

namespace InscryptionBlazor.Infrastructure.Realtime;

[Authorize]
public sealed class LobbyHub(GamePresence presence) : Hub
{
    public static string UserGroup(int userId) => $"user:{userId}";
    public override async Task OnConnectedAsync()
    {
        var userId = Context.User?.FindFirstValue(ClaimTypes.NameIdentifier);
        if (!int.TryParse(userId, out var id)) { Context.Abort(); return; }
        await Groups.AddToGroupAsync(Context.ConnectionId, UserGroup(id));
        var previous = await presence.ConnectAsync(id, Context);
        if (previous is not null && previous.ConnectionId != Context.ConnectionId)
        {
            try { await Clients.Client(previous.ConnectionId).SendAsync("SessionReplaced"); }
            finally { previous.Abort(); }
        }
        await base.OnConnectedAsync();
    }
    public override async Task OnDisconnectedAsync(Exception? exception)
    {
        var userId = Context.User?.FindFirstValue(ClaimTypes.NameIdentifier);
        if (int.TryParse(userId, out var id)) await presence.DisconnectAsync(id, Context.ConnectionId);
        await base.OnDisconnectedAsync(exception);
    }
}
