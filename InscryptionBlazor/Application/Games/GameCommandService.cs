namespace InscryptionBlazor.Application.Games;

public sealed class GameCommandService(IGameCommandRepository repository)
{
    public Task PlayCardAsync(int gameId, int userId, int handCardId, int column, int[] sacrifices)
    {
        if (gameId <= 0 || handCardId <= 0 || column is < 0 or > 3 || sacrifices.Length > 8 || sacrifices.Any(id => id <= 0))
            throw new GameCommandException("INVALID_INPUT");
        return repository.PlayCardAsync(gameId, userId, handCardId, column, sacrifices);
    }
    public Task DrawAsync(int gameId, int userId, int stage, string deck)
    {
        if (stage is not (0 or 1) || deck is not ("MAIN" or "SQUIRREL"))
            throw new GameCommandException("INVALID_INPUT");
        return repository.DrawAsync(gameId, userId, stage, deck);
    }

    public Task<BattleResult?> FinishAsync(int gameId, int userId, int stage)
    {
        if (stage is not (2 or 3)) throw new GameCommandException("INVALID_INPUT");
        return repository.FinishAsync(gameId, userId, stage);
    }

    public Task<SurrenderResult> SurrenderAsync(int gameId, int userId) => repository.SurrenderAsync(gameId, userId);
}
