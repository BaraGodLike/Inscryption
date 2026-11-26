using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Rewards;

public interface IRewardRepository
{
    Task<bool> IsAvailableAsync(int userId);
    Task<Reward?> GetNextAsync(int userId);
    Task ClaimAsync(int userId, int rewardId, int? selectedId);
}

public sealed class RewardOperationException(string code) : Exception(code);
