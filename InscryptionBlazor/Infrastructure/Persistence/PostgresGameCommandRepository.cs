using Dapper;
using InscryptionBlazor.Application.Games;
using Npgsql;

namespace InscryptionBlazor.Infrastructure.Persistence;

public sealed class PostgresGameCommandRepository(NpgsqlDataSource database) : IGameCommandRepository
{
    public Task PlayCardAsync(int gameId, int userId, int handCardId, int column, int[] sacrifices) =>
        ExecuteAsync("SELECT sp_game_play_card_timed(@gameId, @userId, @handCardId, @column, @sacrifices)",
            new { gameId, userId, handCardId, column, sacrifices });

    public Task DrawAsync(int gameId, int userId, int stage, string deck) =>
        ExecuteAsync("SELECT sp_game_draw_card_timed(@gameId, @userId, @stage, @deck)", new { gameId, userId, stage, deck });

    public async Task<BattleResult?> FinishAsync(int gameId, int userId, int stage)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            await using var transaction = await connection.BeginTransactionAsync();
            await connection.ExecuteAsync("SELECT sp_game_finish_play_timed(@gameId, @userId, @stage)",
                new { gameId, userId, stage }, transaction);
            var result = stage == 3
                ? await PostgresCombat.ResolveAsync(connection, transaction, gameId, 4)
                : null;
            await transaction.CommitAsync();
            return result;
        }
        catch (PostgresException ex) when (ex.SqlState == "P0001") { throw new GameCommandException(ex.MessageText); }
    }

    private async Task ExecuteAsync(string sql, object parameters)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            await connection.ExecuteAsync(sql, parameters);
        }
        catch (PostgresException ex) when (ex.SqlState == "P0001") { throw new GameCommandException(ex.MessageText); }
    }

    public async Task<SurrenderResult> SurrenderAsync(int gameId, int userId)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            return await connection.QuerySingleAsync<SurrenderResult>(
                "SELECT winner_user_id AS WinnerUserId, winner_delta AS WinnerDelta, loser_delta AS LoserDelta FROM sp_game_surrender(@gameId, @userId)", new { gameId, userId });
        }
        catch (PostgresException ex) when (ex.SqlState == "P0001") { throw new GameCommandException(ex.MessageText); }
    }
}
