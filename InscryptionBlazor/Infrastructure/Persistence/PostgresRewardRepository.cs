using System.Text.Json;
using Dapper;
using InscryptionBlazor.Application.Rewards;
using InscryptionBlazor.Model;
using Npgsql;

namespace InscryptionBlazor.Infrastructure.Persistence;

public sealed class PostgresRewardRepository(NpgsqlDataSource database) : IRewardRepository
{
    public async Task<bool> IsAvailableAsync(int userId)
    {
        await using var connection = await database.OpenConnectionAsync();
        return await connection.ExecuteScalarAsync<bool>(
            "SELECT (fn_reward_available(@userId)).id IS NOT NULL", new { userId });
    }

    public async Task<Reward?> GetNextAsync(int userId)
    {
        await using var connection = await database.OpenConnectionAsync();
        try
        {
            var rows = (await connection.QueryAsync<OptionRow>("""
                SELECT o.award_id AS Id, o.award_rating AS Rating, o.award_kind::text AS Kind,
                    o.option_card_id AS CardId, o.option_card_instance_id AS InstanceId, o.card_name AS Name,
                    o.damage AS Damage, o.hp::int AS Hp, o.cost::int AS Cost, o.type_cost::text AS CostType,
                    c.art_path AS ArtPath,
                    array_to_json(ARRAY(
                        SELECT a.name FROM card_abilities ca JOIN abilities a ON a.id = ca.ability_id
                        WHERE ca.card_id = c.id ORDER BY a.id
                    ))::text AS Abilities
                FROM sp_reward_get_next(@userId) o LEFT JOIN cards c ON c.id = o.option_card_id
                ORDER BY o.option_card_instance_id, o.option_card_id
                """, new { userId })).AsList();
            if (rows.Count == 0) return null;

            var definition = rows[0];
            var options = rows.Where(row => row.CardId.HasValue).Select(row => new RewardOption(
                row.InstanceId, new GameCard(row.CardId!.Value, row.Name!, row.Damage, row.Hp, row.Cost,
                    row.CostType!, JsonSerializer.Deserialize<string[]>(row.Abilities)!, row.ArtPath))).ToArray();
            return new Reward(definition.Id, definition.Rating, definition.Kind, options);
        }
        catch (PostgresException ex) when (ex.SqlState == "P0001") { throw new RewardOperationException(ex.MessageText); }
    }

    public async Task ClaimAsync(int userId, int rewardId, int? selectedId)
    {
        await using var connection = await database.OpenConnectionAsync();
        try
        {
            await connection.ExecuteAsync(
                "SELECT sp_reward_claim(@userId, @rewardId, @selectedId)", new { userId, rewardId, selectedId });
        }
        catch (PostgresException ex) when (ex.SqlState == "P0001") { throw new RewardOperationException(ex.MessageText); }
    }

    private sealed record OptionRow(int Id, int Rating, string Kind, int? CardId, int? InstanceId,
        string? Name, int Damage, int Hp, int Cost, string? CostType, string? ArtPath, string Abilities);
}
