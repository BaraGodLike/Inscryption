using InscryptionBlazor.Infrastructure.Realtime;

namespace InscryptionBlazor.Infrastructure.Persistence;

internal sealed class GameStageWorker(
    PostgresGameLifecycle games, GamePresence presence, ILogger<GameStageWorker> logger) : BackgroundService
{
    public override async Task StartAsync(CancellationToken cancellationToken)
    {
        // No connections survive a process restart.
        await games.PauseAllAsync(cancellationToken);
        await base.StartAsync(cancellationToken);
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                foreach (var gameId in await presence.FindPendingAsync(stoppingToken))
                {
                    if (stoppingToken.IsCancellationRequested) return;
                    try { await presence.AdvanceAsync(gameId, stoppingToken); }
                    catch (Exception ex) when (!stoppingToken.IsCancellationRequested)
                    {
                        logger.LogWarning(ex, "Could not advance game {GameId}", gameId);
                    }
                }
            }
            catch (Exception ex) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogWarning(ex, "Could not check pending game stages");
            }
        }
    }

    public override async Task StopAsync(CancellationToken cancellationToken)
    {
        await base.StopAsync(cancellationToken);
        await presence.StopAsync(cancellationToken);
    }
}
