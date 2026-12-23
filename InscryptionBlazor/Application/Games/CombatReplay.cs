using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Games;

public sealed record CombatSlot(int UserId, int Row, int Column);
public sealed record CombatPiece(CombatSlot Slot, GameCard Card);
public sealed record CombatStep(string Kind, CombatSlot Source, CombatSlot? Target = null,
    int Damage = 0, int? TargetHp = null, int? Scales = null, GameCard? Card = null);
public sealed record CombatReplay(Guid Id, int Scales, CombatPiece[] Board, IReadOnlyList<CombatStep> Steps,
    DateTime? NextDeadline, BattleResult? Result);
