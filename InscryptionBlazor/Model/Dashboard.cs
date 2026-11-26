namespace InscryptionBlazor.Model;

public sealed record Profile(string Nickname, int Rating, int MaxRating);
public sealed record ActiveGame(int GameId, string OpponentNickname, int CurrentStage);
public sealed record RankingEntry(long Rank, int UserId, string Nickname, int Rating);
public sealed record PublicLobby(int HostId, string HostNickname, int HostRating, int? DrawSeconds, int? PlaySeconds);
public sealed record CollectionCard(int InstanceId, string Name, int Damage, short Hp, short Cost, string CostType, string? Ability, string? ArtPath);
public sealed record DashboardSnapshot(Profile Profile, IReadOnlyList<ActiveGame> Games, IReadOnlyList<RankingEntry> Rankings, IReadOnlyList<PublicLobby> Lobbies);
