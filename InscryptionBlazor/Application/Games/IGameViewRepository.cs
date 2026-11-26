using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Games;

public interface IGameViewRepository
{
    Task<GameView?> GetForUserAsync(int gameId, int userId);
}

public sealed class GameAccessDeniedException : Exception { }
