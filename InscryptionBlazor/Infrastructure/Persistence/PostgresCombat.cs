using System.Text.Json;
using Dapper;
using InscryptionBlazor.Application.Games;
using Npgsql;

namespace InscryptionBlazor.Infrastructure.Persistence;

internal static class PostgresCombat
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    // The caller holds the game row lock. Keep calculation and all stage writes
    // in the same transaction so a failure cannot leave half of a round applied.
    public static async Task<CombatReplay> ResolveAsync(
        NpgsqlConnection connection, NpgsqlTransaction transaction, int gameId, int stage)
    {
        var game = await connection.QuerySingleAsync<CombatGame>("""
            SELECT attack_id AS AttackId, defense_id AS DefenseId, scales_position AS Scales
            FROM games WHERE id = @gameId
            """, new { gameId }, transaction);
        var rules = await connection.QueryAsync<CardRuleRow>("""
            SELECT c.id, c.name, c.damage, c.hp::int AS Hp, cub.cub_id AS AdultId,
                   coalesce(json_agg(a.name ORDER BY a.id) FILTER (WHERE a.id IS NOT NULL), '[]'::json)::text AS Abilities,
                   c.cost::int AS Cost, c.type_cost::text AS CostType, c.art_path AS ArtPath
            FROM cards c
            LEFT JOIN cubs cub ON cub.parent_id = c.id
            LEFT JOIN card_abilities ca ON ca.card_id = c.id
            LEFT JOIN abilities a ON a.id = ca.ability_id
            GROUP BY c.id, cub.cub_id
            """, transaction: transaction);
        var catalog = rules.ToDictionary(rule => rule.Id, rule =>
            new CardRules(rule.Id, rule.Name, rule.Damage, rule.Hp, rule.AdultId,
                JsonSerializer.Deserialize<string[]>(rule.Abilities)!.ToHashSet(), rule.Cost, rule.CostType, rule.ArtPath));
        var steps = new List<CombatStep>();
        var (round, attacker, defender) = await ReadRound(game.Scales);
        var initialBoard = round.Snapshot();

        if (stage == 4)
        {
            var moves = JsonSerializer.Serialize(round.Move(), JsonOptions);
            await connection.ExecuteAsync("SELECT sp_game_apply_move_result(@gameId, CAST(@moves AS jsonb))",
                new { gameId, moves }, transaction);
            stage = 5;
        }

        for (; stage <= 6; stage++)
        {
            var changes = JsonSerializer.Serialize(round.Attack(stage == 6), JsonOptions);
            var scales = round.Scales;
            var loserRating = 0;
            if (Math.Abs(scales) >= 5)
            {
                var opponentIds = new[] { attacker.UserId, defender.UserId };
                var ratings = (await connection.QueryAsync<RatingRow>("""
                    SELECT id, rating FROM users WHERE id = ANY(@opponentIds) ORDER BY id FOR UPDATE
                    """, new { opponentIds }, transaction)).AsList();
                loserRating = scales > 0 ? ratings[1].Rating : ratings[0].Rating;
            }
            var outcome = await connection.QuerySingleAsync<AttackOutcome>("""
                SELECT winner_user_id AS WinnerUserId, rating_delta AS RatingDelta
                FROM sp_game_apply_attack_result(@gameId, @stage, CAST(@changes AS jsonb), @scales)
                """, new { gameId, stage, changes, scales }, transaction);
            if (outcome.WinnerUserId is int winner)
                return new CombatReplay(Guid.NewGuid(), game.Scales, initialBoard, steps, null,
                    new BattleResult(winner, outcome.RatingDelta, -Math.Min(25, loserRating)));
            if (stage == 5)
                (round, attacker, defender) = await ReadRound(scales);
        }

        await connection.ExecuteAsync("SELECT sp_game_resolve_forced_draws(@gameId)", new { gameId }, transaction);
        var nextDeadline = await connection.ExecuteScalarAsync<DateTime?>(
            "SELECT end_of_stage FROM games WHERE id = @gameId", new { gameId }, transaction);
        return new CombatReplay(Guid.NewGuid(), game.Scales, initialBoard, steps, nextDeadline, null);

        async Task<(CombatRound Round, CombatPlayer Attacker, CombatPlayer Defender)> ReadRound(int scales)
        {
            var players = (await connection.QueryAsync<CombatPlayer>("""
                SELECT id, user_id AS UserId, bones FROM players WHERE id IN (@AttackId, @DefenseId)
                """, game, transaction)).ToDictionary(player => player.Id);
            var board = await connection.QueryAsync<CombatCard>("""
                SELECT id, player_id AS PlayerId, card_id AS CardId,
                    source_card_instance_id AS SourceCardInstanceId, row_no::int AS Row,
                    column_no::int AS Column, damage, hp, ability_state AS AbilityState
                FROM board_cards WHERE player_id IN (@AttackId, @DefenseId)
                """, game, transaction);
            var first = players[game.AttackId];
            var second = players[game.DefenseId];
            return (new CombatRound(catalog, board, first, second, scales, steps), first, second);
        }
    }

    private sealed record CombatGame(int AttackId, int DefenseId, int Scales);
    private sealed record CardRuleRow(int Id, string Name, int Damage, int Hp, int? AdultId, string Abilities,
        int Cost, string CostType, string? ArtPath);
    private sealed record RatingRow(int Id, int Rating);
    private sealed record AttackOutcome(int? WinnerUserId, int RatingDelta);
}
