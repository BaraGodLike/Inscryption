using InscryptionBlazor.Application.Games;
using Microsoft.AspNetCore.SignalR;

namespace InscryptionBlazor.Infrastructure.Realtime;

internal static class GameNotifications
{
    public static async Task RoundAsync(IClientProxy participants, int gameId, CombatReplay? replay,
        CancellationToken cancellationToken = default)
    {
        if (replay is { Steps.Count: > 0 })
            await participants.SendAsync("RoundResolved", gameId, replay, cancellationToken);
        if (replay?.Result is { } result)
            await participants.SendAsync("GameEnded", gameId, result.WinnerUserId, result.WinnerDelta,
                result.LoserDelta, cancellationToken);
        else
            await participants.SendAsync("GameChanged", gameId, cancellationToken);
    }
}
