using InscryptionBlazor.Model;

namespace InscryptionBlazor.Application.Games;

internal sealed record CombatPlayer(int Id, int UserId, int Bones);
internal sealed record CombatCard(int Id, int PlayerId, int CardId, int? SourceCardInstanceId,
    int Row, int Column, int Damage, int Hp, int AbilityState);
internal sealed record CardRules(int Id, string Name, int Damage, int Hp, int? AdultId, HashSet<string> Abilities,
    int Cost, string CostType, string? ArtPath);

internal sealed class CombatRound(
    IReadOnlyDictionary<int, CardRules> catalog, IEnumerable<CombatCard> cards,
    CombatPlayer attacker, CombatPlayer defender, int scales, List<CombatStep> steps)
{
    private const int Battle = 1;
    private const int Fog = 0;
    private const int RunnerLeft = 1;
    private const int SurvivedRound = 2;
    private readonly Dictionary<int, CombatCard> board = cards.ToDictionary(card => card.Id);
    private readonly Dictionary<int, int> bones = new() { [attacker.Id] = attacker.Bones, [defender.Id] = defender.Bones };
    private readonly List<object> additions = [];
    public int Scales { get; private set; } = scales;
    public CombatPiece[] Snapshot() => board.Values.Select(card => new CombatPiece(Slot(card), Describe(card))).ToArray();
    public static string RunnerDirection(int abilityState) => (abilityState & RunnerLeft) == 0 ? "right" : "left";

    private CombatSlot Slot(CombatCard card) =>
        new(card.PlayerId == attacker.Id ? attacker.UserId : defender.UserId, card.Row, card.Column);

    private GameCard Describe(CombatCard card)
    {
        var rules = catalog[card.CardId];
        return new GameCard(card.Id, rules.Name, card.Damage, card.Hp, rules.Cost, rules.CostType,
            rules.Abilities.ToArray(), rules.ArtPath,
            rules.Abilities.Contains("Runner") ? RunnerDirection(card.AbilityState) : null);
    }

    public object[] Move()
    {
        var changes = new List<object>();
        var lastColumn = MoveFog(attacker.Id, changes);
        if (lastColumn is int target && At(defender.Id, Battle, target) is null)
        {
            var guardian = Row(defender.Id, Battle).FirstOrDefault(card => Has(card, "Guardian"));
            if (guardian is not null) MoveCard(guardian, Battle, target, changes, "guard");
        }
        MoveFog(defender.Id, changes);
        return changes.ToArray();
    }

    private int? MoveFog(int playerId, List<object> changes)
    {
        int? lastColumn = null;
        foreach (var card in Row(playerId, Fog))
        {
            if (At(playerId, Battle, card.Column) is not null) continue;
            MoveCard(card, Battle, card.Column, changes);
            lastColumn = card.Column;
        }
        return lastColumn;
    }

    private void MoveCard(CombatCard card, int row, int column, List<object> changes, string kind = "move")
    {
        var moved = card with { Row = row, Column = column };
        board[card.Id] = moved;
        changes.Add(new { card.Id, Row = row, Column = column });
        steps.Add(new CombatStep(kind, Slot(card), Slot(moved)));
    }

    public object[] Attack(bool defenderAttacks)
    {
        var before = board.Values.ToArray();
        var previousBones = new Dictionary<int, int>(bones);
        additions.Clear();
        var side = defenderAttacks ? defender : attacker;
        var opponent = defenderAttacks ? attacker : defender;
        var sign = side.UserId < opponent.UserId ? 1 : -1;

        // Snapshot the attack order so a Runner moving right cannot attack twice.
        foreach (var queued in Row(side.Id, Battle))
        {
            if (!board.TryGetValue(queued.Id, out var card)) continue;
            card = Evolve(card);
            var columns = Has(card, "Split Strike") ? new[] { card.Column - 1, card.Column + 1 } : [card.Column];
            foreach (var column in columns)
            {
                if (!board.TryGetValue(card.Id, out var liveCard)) break;
                if (column is >= 0 and < 4) Strike(liveCard, opponent.Id, column, sign);
            }
            if (board.TryGetValue(card.Id, out var survivor) && Has(survivor, "Runner")) Run(survivor);
        }

        if (defenderAttacks)
            foreach (var card in board.Values.Where(card => Has(card, "Fledgling")).ToArray())
                board[card.Id] = card with { AbilityState = card.AbilityState | SurvivedRound };

        return AttackChanges(before, previousBones);
    }

    private CombatCard Evolve(CombatCard card)
    {
        if ((card.AbilityState & SurvivedRound) == 0 || !Has(card, "Fledgling")
            || catalog[card.CardId].AdultId is not int adultId) return card;
        var adult = catalog[adultId];
        var evolved = card with { CardId = adultId, Damage = adult.Damage, Hp = adult.Hp, AbilityState = 0 };
        board[card.Id] = evolved;
        steps.Add(new CombatStep("evolve", Slot(card), Card: Describe(evolved)));
        return evolved;
    }

    private void Strike(CombatCard card, int opponent, int column, int sign)
    {
        var damage = EffectiveDamage(card, opponent);
        var target = At(opponent, Battle, column);
        if (target is null || Has(target, "Amphibian") || (Has(card, "Flying") && !Has(target, "Mighty Leap")))
        {
            Scales += sign * damage;
            steps.Add(new CombatStep("direct", Slot(card), Damage: damage, Scales: Scales));
            return;
        }

        var lethal = Has(card, "Death Touch");
        var spikes = damage > 0 && Has(target, "Spikes");
        if (damage > 0 && Has(target, "Hive"))
        {
            var bee = catalog.Values.Single(rule => rule.Name == "Bee");
            AddHand(target.PlayerId, bee.Id, null);
        }
        Hit("strike", card, target, lethal ? target.Hp : damage);
        if (spikes) Hit("spikes", target, card, 1);
        if (!lethal && damage > target.Hp && At(opponent, Fog, column) is { } behind)
            Hit("overflow", target, behind, damage - target.Hp);
    }

    private void Hit(string kind, CombatCard source, CombatCard target, int damage)
    {
        steps.Add(new CombatStep(kind, Slot(source), Slot(target), Math.Min(target.Hp, damage), Math.Max(0, target.Hp - damage)));
        Hurt(target, damage);
    }

    private int EffectiveDamage(CombatCard card, int opponent)
    {
        var damage = Has(card, "Ant") ? Row(card.PlayerId, Battle).Count(ally => Has(ally, "Ant")) : card.Damage;
        foreach (var column in new[] { card.Column - 1, card.Column + 1 })
            if (At(card.PlayerId, Battle, column) is { } ally && Has(ally, "Leader")) damage++;
        if (At(opponent, Battle, card.Column) is { } enemy && Has(enemy, "Stinky")) damage--;
        return Math.Max(0, damage);
    }

    private void Hurt(CombatCard card, int damage)
    {
        if (damage < card.Hp)
        {
            board[card.Id] = card with { Hp = card.Hp - damage };
            return;
        }
        board.Remove(card.Id);
        bones[card.PlayerId] += Has(card, "Bone King") ? 4 : 1;
        if (Has(card, "Unkillable")) AddHand(card.PlayerId, card.CardId, card.SourceCardInstanceId);
    }

    private void Run(CombatCard card)
    {
        var column = card.Column + ((card.AbilityState & RunnerLeft) == 0 ? 1 : -1);
        var moved = column is >= 0 and < 4 && At(card.PlayerId, Battle, column) is null
            ? card with { Column = column }
            : card with { AbilityState = card.AbilityState ^ RunnerLeft };
        board[card.Id] = moved;
        if (moved.Column != card.Column) steps.Add(new CombatStep("move", Slot(card), Slot(moved)));
        else steps.Add(new CombatStep("turn", Slot(card), Card: Describe(moved)));
    }

    private object[] AttackChanges(CombatCard[] before, Dictionary<int, int> previousBones)
    {
        var changes = new List<object>();
        var replacements = new List<CombatCard>();
        foreach (var old in before)
        {
            if (!board.TryGetValue(old.Id, out var card))
                changes.Add(new { Op = "delete_board", old.Id });
            else if (old.CardId != card.CardId || old.Column != card.Column)
            {
                changes.Add(new { Op = "delete_board", old.Id });
                replacements.Add(card);
            }
            else if (old != card)
                changes.Add(new { Op = "update_board", card.Id, card.Hp, card.AbilityState });
        }
        // Vacate every changed slot before inserting movers or evolved cards.
        foreach (var card in replacements)
            changes.Add(new { Op = "add_board", card.PlayerId, card.CardId, card.SourceCardInstanceId,
                card.Row, card.Column, card.Damage, card.Hp, card.AbilityState });
        changes.AddRange(additions);
        foreach (var entry in bones)
            if (entry.Value != previousBones[entry.Key])
                changes.Add(new { Op = "set_bones", PlayerId = entry.Key, Bones = entry.Value });
        return changes.ToArray();
    }

    private void AddHand(int playerId, int cardId, int? sourceCardInstanceId) =>
        additions.Add(new { Op = "add_hand", PlayerId = playerId, CardId = cardId, SourceCardInstanceId = sourceCardInstanceId });
    private bool Has(CombatCard card, string ability) => card.Row == Battle && catalog[card.CardId].Abilities.Contains(ability);
    private CombatCard? At(int player, int row, int column) =>
        board.Values.FirstOrDefault(card => card.PlayerId == player && card.Row == row && card.Column == column);
    private CombatCard[] Row(int player, int row) =>
        board.Values.Where(card => card.PlayerId == player && card.Row == row).OrderBy(card => card.Column).ToArray();
}
