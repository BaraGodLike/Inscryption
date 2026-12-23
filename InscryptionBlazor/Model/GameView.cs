namespace InscryptionBlazor.Model;

public sealed record GamePlayer(int UserId, string Nickname);
public sealed record GameCard(int Id, string Name, int Damage, int Hp, int Cost, string CostType, string[] Abilities,
    string? ArtPath, string? RunnerDirection = null);
public sealed record GameBoardCard(bool IsMine, int Row, int Column, GameCard Card);
public sealed record GameView(int GameId, int CurrentStage, DateTime? EndOfStage, int ScalesPosition,
    GamePlayer Me, GamePlayer Opponent, bool IsMyTurn, int MyMainDeckCount, int MySquirrelCount, int MyBones,
    GameCard[] MyHand, GameBoardCard[] Board, bool IsPaused, int? PausedRemainingSeconds);
