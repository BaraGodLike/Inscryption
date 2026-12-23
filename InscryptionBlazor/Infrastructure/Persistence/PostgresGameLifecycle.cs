using Dapper;
using InscryptionBlazor.Application.Games;
using Npgsql;

namespace InscryptionBlazor.Infrastructure.Persistence;

public sealed class PostgresGameLifecycle(NpgsqlDataSource database)
{
    internal sealed record Change(int GameId, int Attacker, int Defender, CombatReplay? Replay);
    private sealed record GameStage(int Stage, int Attacker, int Defender, bool Paused, bool Expired, bool EmptyPlay);

    // Both discovery and the locked recheck use the same test for an empty Play stage.
    private const string EmptyPlay = """
        g.current_stage IN (2, 3) AND NOT EXISTS (
            SELECT 1 FROM hand_cards h
            WHERE h.player_id = CASE g.current_stage WHEN 2 THEN g.attack_id ELSE g.defense_id END
        )
        """;

    public async Task<int[]> FindPendingAsync(int[] online, CancellationToken cancellationToken)
    {
        await using var connection = await database.OpenConnectionAsync(cancellationToken);
        return (await connection.QueryAsync<int>(new CommandDefinition($"""
            SELECT g.id
            FROM games g JOIN players a ON a.id = g.attack_id JOIN players d ON d.id = g.defense_id
            CROSS JOIN LATERAL (
                SELECT a.user_id = ANY(@online) OR d.user_id = ANY(@online) AS has_online_player
            ) presence
            WHERE (g.paused_at IS NULL AND (
                       NOT presence.has_online_player OR g.current_stage BETWEEN 4 AND 6 OR g.end_of_stage <= now()
                       OR ({EmptyPlay})
                   ))
               OR (g.paused_at IS NOT NULL AND presence.has_online_player)
            ORDER BY g.id
            """, new { online }, cancellationToken: cancellationToken))).ToArray();
    }

    public async Task<int[]> FindForUserAsync(int userId, CancellationToken cancellationToken)
    {
        await using var connection = await database.OpenConnectionAsync(cancellationToken);
        return (await connection.QueryAsync<int>(new CommandDefinition("""
            SELECT g.id FROM players p JOIN games g ON p.id IN (g.attack_id, g.defense_id)
            WHERE p.user_id = @userId ORDER BY g.id
            """, new { userId }, cancellationToken: cancellationToken))).ToArray();
    }

    public async Task PauseAllAsync(CancellationToken cancellationToken)
    {
        await using var connection = await database.OpenConnectionAsync(cancellationToken);
        await connection.ExecuteAsync(new CommandDefinition("""
            WITH pause_time AS (SELECT clock_timestamp() AS moment)
            UPDATE games
            SET paused_at = moment, end_of_stage = NULL,
                paused_remaining = CASE WHEN end_of_stage IS NOT NULL
                    THEN GREATEST(end_of_stage - moment, INTERVAL '0') END
            FROM pause_time
            WHERE paused_at IS NULL
            """, cancellationToken: cancellationToken));
    }

    internal async Task<Change?> ProcessAsync(int gameId, Func<int, bool> isOnline, bool advance,
        CancellationToken cancellationToken)
    {
        await using var connection = await database.OpenConnectionAsync(cancellationToken);
        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);
        var game = await connection.QuerySingleOrDefaultAsync<GameStage>(new CommandDefinition($"""
            SELECT current_stage AS Stage, a.user_id AS Attacker, d.user_id AS Defender,
                paused_at IS NOT NULL AS Paused, COALESCE(end_of_stage <= clock_timestamp(), FALSE) AS Expired,
                ({EmptyPlay}) AS EmptyPlay
            FROM games g JOIN players a ON a.id = g.attack_id JOIN players d ON d.id = g.defense_id
            WHERE g.id = @gameId
            FOR UPDATE OF g
            """, new { gameId }, transaction, cancellationToken: cancellationToken));
        if (game is null) return null;

        var shouldPause = !isOnline(game.Attacker) && !isOnline(game.Defender);
        CombatReplay? result = null;
        if (game.Paused != shouldPause)
        {
            await connection.ExecuteAsync(new CommandDefinition("SELECT sp_game_set_stage_paused(@gameId, @shouldPause)",
                new { gameId, shouldPause }, transaction, cancellationToken: cancellationToken));
        }
        else if (advance && !shouldPause && (game.Expired || game.Stage >= 4 || game.EmptyPlay))
        {
            var stage = game.Stage;
            if (stage <= 3)
            {
                stage = await connection.ExecuteScalarAsync<int>(new CommandDefinition(
                    "SELECT current_stage FROM sp_game_auto_resolve_stage(@gameId)",
                    new { gameId }, transaction, cancellationToken: cancellationToken));
            }

            if (stage >= 4)
                result = await PostgresCombat.ResolveAsync(connection, transaction, gameId, stage);
            else if (stage == 1)
                await connection.ExecuteAsync(new CommandDefinition("SELECT sp_game_resolve_forced_draws(@gameId)",
                    new { gameId }, transaction, cancellationToken: cancellationToken));
        }
        else return null;

        await transaction.CommitAsync(cancellationToken);
        return new Change(gameId, game.Attacker, game.Defender, result);
    }
}
