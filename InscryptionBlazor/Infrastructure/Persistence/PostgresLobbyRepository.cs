using Dapper;
using InscryptionBlazor.Application.Lobbies;
using InscryptionBlazor.Model;
using Npgsql;
using System.Security.Cryptography;

namespace InscryptionBlazor.Infrastructure.Persistence;

public sealed class PostgresLobbyRepository(NpgsqlDataSource database) : ILobbyRepository
{
    public async Task<LobbyState?> GetMineAsync(int userId)
    {
        await using var connection = await database.OpenConnectionAsync();
        return await connection.QuerySingleOrDefaultAsync<LobbyState>(
            "SELECT host_id AS HostId, host_nickname AS HostNickname, guest_id AS GuestId, guest_nickname AS GuestNickname, is_closed AS IsClosed, draw_seconds AS DrawSeconds, play_seconds AS PlaySeconds, host_ready AS HostReady, guest_ready AS GuestReady FROM fn_lobby_get_for_user(@userId)", new { userId });
    }

    public Task CreateAsync(int userId, bool isPrivate, int? drawSeconds, int? playSeconds) => ExecuteAsync(
        isPrivate ? "SELECT sp_lobby_create_private_safe(@userId, @drawSeconds, @playSeconds)" : "SELECT sp_lobby_create_public_safe(@userId, @drawSeconds, @playSeconds)", new { userId, drawSeconds, playSeconds });
    public Task JoinPublicAsync(int userId, int hostId) => ExecuteAsync(
        "SELECT sp_lobby_join_public_safe(@hostId, @userId)", new { hostId, userId });
    public Task LeaveAsync(int userId, int hostId) => ExecuteAsync(
        "SELECT sp_lobby_leave(@hostId, @userId)", new { hostId, userId });
    public async Task<Guid?> GetInviteGenerationAsync(int hostId)
    {
        await using var connection = await database.OpenConnectionAsync();
        return await connection.QuerySingleOrDefaultAsync<Guid?>("SELECT fn_lobby_invite_generation(@hostId)", new { hostId });
    }
    public Task JoinInvitedAsync(int userId, int hostId, Guid generation) => ExecuteAsync(
        "SELECT sp_lobby_join_invited_safe(@hostId, @userId, @generation)", new { hostId, userId, generation });
    public Task UpdateSettingsAsync(int userId, int hostId, bool isPrivate, int? drawSeconds, int? playSeconds) => ExecuteAsync(
        "SELECT sp_lobby_update_settings_safe(@hostId, @userId, @isPrivate, @drawSeconds, @playSeconds)", new { hostId, userId, isPrivate, drawSeconds, playSeconds });
    public Task KickGuestAsync(int userId, int hostId) => ExecuteAsync(
        "SELECT sp_lobby_kick_guest(@hostId, @userId)", new { hostId, userId });

    public async Task<LobbyReadyResult> SetReadyAsync(int userId, int hostId, bool ready)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            await using var transaction = await connection.BeginTransactionAsync();
            var shouldStart = await connection.ExecuteScalarAsync<bool>(
                "SELECT should_start FROM sp_lobby_set_ready(@hostId, @userId, @ready)", new { hostId, userId, ready }, transaction);
            var lobby = await connection.QuerySingleAsync<LobbyParticipants>(
                "SELECT host_id AS HostId, guest_id AS GuestId FROM fn_lobby_get_for_user(@userId)", new { userId }, transaction);
            if (!shouldStart)
            {
                await transaction.CommitAsync();
                return new LobbyReadyResult(null, lobby.HostId, lobby.GuestId);
            }
            var guestId = lobby.GuestId ?? throw new InvalidOperationException("A ready lobby must have a guest.");
            var attacker = RandomNumberGenerator.GetInt32(2) == 0 ? lobby.HostId : guestId;
            var gameId = await connection.ExecuteScalarAsync<int>(
                "SELECT game_id FROM sp_game_start_from_lobby(@hostId, @attacker)", new { hostId, attacker }, transaction);
            await transaction.CommitAsync();
            return new LobbyReadyResult(gameId, lobby.HostId, lobby.GuestId);
        }
        catch (PostgresException ex) when (ex.SqlState == "P0001") { throw new LobbyOperationException(ex.MessageText); }
    }

    private sealed record LobbyParticipants(int HostId, int? GuestId);

    private async Task ExecuteAsync(string sql, object parameters)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            await connection.ExecuteAsync(sql, parameters);
        }
        catch (PostgresException ex) when (ex.SqlState == "P0001") { throw new LobbyOperationException(ex.MessageText); }
    }
}
