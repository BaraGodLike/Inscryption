namespace InscryptionBlazor.Model;

internal static class BattleDamage
{
    public static int Calculate(int damage, IReadOnlyCollection<string> abilities, int column,
        Func<int, IReadOnlyCollection<string>?> alliesInBattle, IReadOnlyCollection<string>? oppositeInBattle)
    {
        if (abilities.Contains("Ant"))
            damage = Enumerable.Range(0, 4).Count(slot => alliesInBattle(slot)?.Contains("Ant") == true);

        if (column > 0 && alliesInBattle(column - 1)?.Contains("Leader") == true) damage++;
        if (column < 3 && alliesInBattle(column + 1)?.Contains("Leader") == true) damage++;
        if (oppositeInBattle?.Contains("Stinky") == true) damage--;

        return Math.Max(0, damage);
    }
}
