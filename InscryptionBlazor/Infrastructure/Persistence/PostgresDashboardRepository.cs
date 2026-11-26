using Dapper;
using InscryptionBlazor.Application.Dashboard;
using InscryptionBlazor.Model;
using Npgsql;

namespace InscryptionBlazor.Infrastructure.Persistence;

public sealed class PostgresDashboardRepository(NpgsqlDataSource database) : IDashboardRepository
{
    public async Task<DashboardSnapshot> GetAsync(int userId)
    {
        await using var connection = await database.OpenConnectionAsync();
        var profile = await connection.QuerySingleAsync<Profile>(
            "SELECT nickname AS Nickname, rating AS Rating, max_rating AS MaxRating FROM fn_user_get_profile(@userId)", new { userId });
        var games = (await connection.QueryAsync<ActiveGame>(
            "SELECT game_id AS GameId, opponent_nickname AS OpponentNickname, current_stage AS CurrentStage FROM fn_game_get_active(@userId)", new { userId })).AsList();
        var rankings = (await connection.QueryAsync<RankingEntry>(
            "SELECT rank_no AS Rank, user_id AS UserId, nickname AS Nickname, rating AS Rating FROM fn_leaderboard_get_page(1, 5)")).AsList();
        var lobbies = (await connection.QueryAsync<PublicLobby>(
            "SELECT host_id AS HostId, host_nickname AS HostNickname, host_rating AS HostRating, sec_to_take_card AS DrawSeconds, sec_to_set_up_card AS PlaySeconds FROM fn_lobby_get_public() WHERE host_id <> @userId", new { userId })).AsList();
        return new DashboardSnapshot(profile, games, rankings, lobbies);
    }

    public async Task<IReadOnlyList<CollectionCard>> GetCollectionAsync(int userId)
    {
        await using var connection = await database.OpenConnectionAsync();
        return (await connection.QueryAsync<CollectionCard>(
            """
            SELECT card_instance_id AS InstanceId, card_name AS Name, damage AS Damage, hp AS Hp, cost AS Cost,
                type_cost::text AS CostType, ability_name AS Ability, art.art_path AS ArtPath
            FROM fn_user_get_cards(@userId) owned
            JOIN LATERAL (SELECT art_path FROM cards WHERE id = owned.card_id) art ON TRUE
            """, new { userId })).AsList();
    }
}
