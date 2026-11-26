using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Dashboard;

public interface IDashboardRepository
{
    Task<DashboardSnapshot> GetAsync(int userId);
    Task<IReadOnlyList<CollectionCard>> GetCollectionAsync(int userId);
}
