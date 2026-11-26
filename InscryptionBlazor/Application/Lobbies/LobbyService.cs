using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Lobbies;

public sealed class LobbyService(ILobbyRepository repository, IInvitationStore invitations)
{
    public Task<LobbyState?> GetMineAsync(int userId) => repository.GetMineAsync(userId);
    public Task CreateAsync(int userId, bool isPrivate, int? drawSeconds, int? playSeconds)
    {
        if (!Valid(drawSeconds) || !Valid(playSeconds)) throw new LobbyOperationException("INVALID_TIMEOUT");
        return repository.CreateAsync(userId, isPrivate, drawSeconds, playSeconds);
    }
    public Task JoinPublicAsync(int userId, int hostId) => repository.JoinPublicAsync(userId, hostId);
    public Task LeaveAsync(int userId, int hostId) => repository.LeaveAsync(userId, hostId);
    public Task<LobbyReadyResult> SetReadyAsync(int userId, int hostId, bool ready) => repository.SetReadyAsync(userId, hostId, ready);
    public async Task<string> CreateInvitationAsync(int userId)
    {
        var generation = await repository.GetInviteGenerationAsync(userId);
        if (generation is null) throw new LobbyOperationException("NOT_PRIVATE_HOST");
        return invitations.Create(new InvitationTarget(userId, generation.Value));
    }
    public Task JoinInvitedAsync(int userId, string token)
    {
        var target = invitations.Find(token) ?? throw new LobbyOperationException("INVALID_INVITATION");
        return repository.JoinInvitedAsync(userId, target.HostId, target.Generation);
    }
    public Task UpdateSettingsAsync(int userId, int hostId, bool isPrivate, int? drawSeconds, int? playSeconds)
    {
        if (!Valid(drawSeconds) || !Valid(playSeconds)) throw new LobbyOperationException("INVALID_TIMEOUT");
        return repository.UpdateSettingsAsync(userId, hostId, isPrivate, drawSeconds, playSeconds);
    }
    public Task KickGuestAsync(int userId, int hostId) => repository.KickGuestAsync(userId, hostId);
    private static bool Valid(int? value) => value is null or >= 1 and <= 1800;
}
