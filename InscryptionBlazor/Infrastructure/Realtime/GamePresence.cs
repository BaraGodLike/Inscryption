using InscryptionBlazor.Infrastructure.Persistence;
using Microsoft.AspNetCore.SignalR;

namespace InscryptionBlazor.Infrastructure.Realtime;

public sealed class GamePresence(PostgresGameLifecycle games, IHubContext<LobbyHub> hub, ILogger<GamePresence> logger)
{
    private readonly Dictionary<int, HubCallerContext> connections = new();
    // Presence changes and worker decisions share this gate. The database row
    // lock additionally serializes them with manual commands.
    private readonly SemaphoreSlim gate = new(1, 1);
    private bool stopping;

    public async Task<HubCallerContext?> ConnectAsync(int userId, HubCallerContext connection)
    {
        await gate.WaitAsync(connection.ConnectionAborted);
        try
        {
            if (stopping)
            {
                connection.Abort();
                return null;
            }

            connections.TryGetValue(userId, out var previous);
            connections[userId] = connection;
            if (previous is not null) return previous;
            await ReconcileUserAsync(userId);
            return null;
        }
        finally { gate.Release(); }
    }

    public async Task DisconnectAsync(int userId, string connectionId)
    {
        await gate.WaitAsync();
        try
        {
            if (!connections.TryGetValue(userId, out var current) || current.ConnectionId != connectionId) return;
            connections.Remove(userId);
            if (!stopping) await ReconcileUserAsync(userId);
        }
        finally { gate.Release(); }
    }

    public async Task<int[]> FindPendingAsync(CancellationToken cancellationToken)
    {
        await gate.WaitAsync(cancellationToken);
        try { return await games.FindPendingAsync(connections.Keys.ToArray(), cancellationToken); }
        finally { gate.Release(); }
    }

    public async Task AdvanceAsync(int gameId, CancellationToken cancellationToken)
    {
        PostgresGameLifecycle.Change? change;
        await gate.WaitAsync(cancellationToken);
        try
        {
            if (stopping) return;
            change = await games.ProcessAsync(gameId, connections.ContainsKey, advance: true, cancellationToken);
        }
        finally { gate.Release(); }
        await NotifyAsync(change, cancellationToken);
    }

    public async Task StopAsync(CancellationToken cancellationToken)
    {
        await gate.WaitAsync(cancellationToken);
        try
        {
            stopping = true;
            await games.PauseAllAsync(cancellationToken);
        }
        finally { gate.Release(); }
    }

    private async Task ReconcileUserAsync(int userId)
    {
        try
        {
            foreach (var gameId in await games.FindForUserAsync(userId, CancellationToken.None))
            {
                var change = await games.ProcessAsync(gameId, connections.ContainsKey, advance: false, CancellationToken.None);
                await NotifyAsync(change, CancellationToken.None);
            }
        }
        catch (Exception ex)
        {
            // The worker also reconciles persisted pause state on each pass.
            logger.LogWarning(ex, "Could not reconcile presence for user {UserId}", userId);
        }
    }

    private async Task NotifyAsync(PostgresGameLifecycle.Change? change, CancellationToken cancellationToken)
    {
        if (change is null) return;
        var participants = hub.Clients.Groups(LobbyHub.UserGroup(change.Attacker), LobbyHub.UserGroup(change.Defender));
        if (change.Result is { } result)
            await participants.SendAsync("GameEnded", change.GameId, result.WinnerUserId, result.WinnerDelta, result.LoserDelta, cancellationToken);
        else
            await participants.SendAsync("GameChanged", change.GameId, cancellationToken);
    }
}
