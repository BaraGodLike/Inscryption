namespace InscryptionBlazor.Model;

public sealed record LobbyState(int HostId, string HostNickname, int? GuestId, string? GuestNickname,
    bool IsClosed, int? DrawSeconds, int? PlaySeconds, bool HostReady, bool GuestReady);
