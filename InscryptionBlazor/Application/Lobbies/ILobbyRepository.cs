using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Lobbies;

public interface ILobbyRepository
{
    Task<LobbyState?> GetMineAsync(int userId);
    Task CreateAsync(int userId, bool isPrivate, int? drawSeconds, int? playSeconds);
    Task JoinPublicAsync(int userId, int hostId);
    Task LeaveAsync(int userId, int hostId);
    Task<LobbyReadyResult> SetReadyAsync(int userId, int hostId, bool ready);
    Task<Guid?> GetInviteGenerationAsync(int hostId);
    Task JoinInvitedAsync(int userId, int hostId, Guid generation);
    Task UpdateSettingsAsync(int userId, int hostId, bool isPrivate, int? drawSeconds, int? playSeconds);
    Task KickGuestAsync(int userId, int hostId);
}

public sealed record LobbyReadyResult(int? GameId, int? HostId, int? GuestId);
public sealed record InvitationTarget(int HostId, Guid Generation);
public interface IInvitationStore
{
    string Create(InvitationTarget target);
    InvitationTarget? Find(string token);
}

public sealed class LobbyOperationException(string code) : Exception(code)
{
    public string Code { get; } = code;
}
