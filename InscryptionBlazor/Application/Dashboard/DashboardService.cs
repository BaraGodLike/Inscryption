using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Dashboard;

public sealed class DashboardService(IDashboardRepository repository)
{
    public Task<DashboardSnapshot> GetAsync(int userId) => repository.GetAsync(userId);
    public Task<IReadOnlyList<CollectionCard>> GetCollectionAsync(int userId) => repository.GetCollectionAsync(userId);
}
