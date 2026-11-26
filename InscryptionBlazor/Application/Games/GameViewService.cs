using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Games;

public sealed class GameViewService(IGameViewRepository repository)
{
    public Task<GameView?> GetForUserAsync(int gameId, int userId) => repository.GetForUserAsync(gameId, userId);
}
