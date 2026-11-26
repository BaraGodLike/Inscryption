namespace InscryptionBlazor.Application.Games;

public interface IGameCommandRepository
{
    Task PlayCardAsync(int gameId, int userId, int handCardId, int column, int[] sacrifices);
    Task DrawAsync(int gameId, int userId, int stage, string deck);
    Task<BattleResult?> FinishAsync(int gameId, int userId, int stage);
    Task<SurrenderResult> SurrenderAsync(int gameId, int userId);
}

public sealed record SurrenderResult(int WinnerUserId, int WinnerDelta, int LoserDelta);
public sealed record BattleResult(int WinnerUserId, int WinnerDelta, int LoserDelta);

public sealed class GameCommandException(string code) : Exception(code)
{
    public string Code { get; } = code;
}
