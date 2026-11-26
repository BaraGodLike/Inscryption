namespace InscryptionBlazor.Model;

public sealed record RewardOption(int? InstanceId, GameCard Card);
public sealed record Reward(int Id, int Rating, string Kind, RewardOption[] Options);
