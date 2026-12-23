using Dapper;
using InscryptionBlazor.Application.Games;
using InscryptionBlazor.Model;
using Npgsql;

namespace InscryptionBlazor.Infrastructure.Persistence;

public sealed class PostgresGameViewRepository(NpgsqlDataSource database) : IGameViewRepository
{
    public async Task<GameView?> GetForUserAsync(int gameId, int userId)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            var rows = (await connection.QueryAsync<StateRow>("""
                SELECT entity_type AS EntityType, game_id AS GameId, attack_player_id AS AttackPlayerId,
                    defense_player_id AS DefensePlayerId, current_stage AS CurrentStage, end_of_stage AS EndOfStage,
                    scales_position AS ScalesPosition, player_id AS PlayerId, user_id AS UserId, nickname AS Nickname,
                    squirrels AS Squirrels, bones AS Bones, entity_id AS EntityId, card_id AS CardId,
                    row_no AS RowNo, column_no AS ColumnNo, damage AS Damage, hp AS Hp, card_name AS CardName,
                    base_damage AS BaseDamage, base_hp AS BaseHp, cost AS Cost, type_cost::text AS CostType,
                    ability_name AS AbilityName, ability_state AS AbilityState, pause.IsPaused,
                    pause.PausedRemainingSeconds, art.art_path AS ArtPath
                FROM fn_game_get_state(@gameId) state
                LEFT JOIN LATERAL (SELECT art_path FROM cards WHERE id = state.card_id) art ON TRUE
                CROSS JOIN (
                    SELECT paused_at IS NOT NULL AS IsPaused,
                        ceil(extract(epoch FROM paused_remaining))::int AS PausedRemainingSeconds
                    FROM games WHERE id = @gameId
                ) pause
                """, new { gameId })).AsList();
            var players = rows.Where(r => r.EntityType == "player").ToArray();
            var me = players.SingleOrDefault(r => r.UserId == userId);
            if (me is null) throw new GameAccessDeniedException();
            var opponent = players.Single(r => r.UserId != userId);
            var game = rows.Single(r => r.EntityType == "game");
            var visible = rows.Where(r => r.EntityType == "board" || (r.EntityType == "hand" && r.UserId == userId)).ToArray();
            var visibleCardIds = visible.Select(r => r.CardId).ToHashSet();
            var abilities = rows.Where(r => r.EntityType == "ability" && visibleCardIds.Contains(r.CardId))
                .GroupBy(r => r.CardId).ToDictionary(g => g.Key!.Value, g => g.Select(r => r.AbilityName!).ToArray());
            GameCard Card(StateRow row)
            {
                var cardAbilities = abilities.GetValueOrDefault(row.CardId!.Value) ?? [];
                var direction = row.AbilityState is int state && cardAbilities.Contains("Runner")
                    ? CombatRound.RunnerDirection(state)
                    : null;
                return new GameCard(row.EntityId!.Value, row.CardName!, row.Damage ?? row.BaseDamage!.Value,
                    row.Hp ?? row.BaseHp!.Value, row.Cost!.Value, row.CostType!, cardAbilities, row.ArtPath, direction);
            }
            var hand = visible.Where(r => r.EntityType == "hand").Select(Card).ToArray();
            var board = visible.Where(r => r.EntityType == "board")
                .Select(r => new GameBoardCard(r.UserId == userId, r.RowNo!.Value, r.ColumnNo!.Value, Card(r))).ToArray();
            var isMyTurn = game.CurrentStage switch
            {
                0 or 2 => me.PlayerId == game.AttackPlayerId,
                1 or 3 => me.PlayerId == game.DefensePlayerId,
                _ => false
            };
            return new GameView(gameId, game.CurrentStage!.Value, game.EndOfStage, game.ScalesPosition!.Value,
                new GamePlayer(me.UserId!.Value, me.Nickname!), new GamePlayer(opponent.UserId!.Value, opponent.Nickname!),
                isMyTurn, rows.Count(r => r.EntityType == "deck" && r.UserId == userId), me.Squirrels!.Value, me.Bones!.Value,
                hand, board, game.IsPaused, game.PausedRemainingSeconds);
        }
        catch (PostgresException ex) when (ex.MessageText == "GAME_NOT_FOUND") { return null; }
    }

    private sealed class StateRow
    {
        public string? EntityType { get; init; }
        public int? AttackPlayerId { get; init; }
        public int? DefensePlayerId { get; init; }
        public int? CurrentStage { get; init; }
        public DateTime? EndOfStage { get; init; }
        public bool IsPaused { get; init; }
        public int? PausedRemainingSeconds { get; init; }
        public int? ScalesPosition { get; init; }
        public int? PlayerId { get; init; }
        public int? UserId { get; init; }
        public string? Nickname { get; init; }
        public int? Squirrels { get; init; }
        public int? Bones { get; init; }
        public int? EntityId { get; init; }
        public int? CardId { get; init; }
        public short? RowNo { get; init; }
        public short? ColumnNo { get; init; }
        public int? Damage { get; init; }
        public int? Hp { get; init; }
        public string? CardName { get; init; }
        public int? BaseDamage { get; init; }
        public short? BaseHp { get; init; }
        public short? Cost { get; init; }
        public string? CostType { get; init; }
        public string? AbilityName { get; init; }
        public int? AbilityState { get; init; }
        public string? ArtPath { get; init; }
    }
}
