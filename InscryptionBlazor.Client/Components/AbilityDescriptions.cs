namespace InscryptionBlazor.Client.Components;

internal static class AbilityDescriptions
{
    public static IReadOnlyDictionary<string, string> All { get; } = new Dictionary<string, string>
    {
        ["Amphibian"] = "Attacks aimed at this card pass through it and hit its owner.",
        ["Ant"] = "Base attack equals the number of allied Ant cards in Battle, including this card.",
        ["Bone King"] = "Gives four bones instead of one when this card dies or is sacrificed in Battle.",
        ["Death Touch"] = "Kills any creature it hits, even with zero attack. Excess damage does not carry through.",
        ["Fledgling"] = "After surviving a full round in Battle, grows into its adult form at full health before its next attack.",
        ["Flying"] = "Attacks the opposing player directly unless blocked by Mighty Leap.",
        ["Guardian"] = "When enemies advance from Fog, the leftmost Guardian already in Battle moves opposite the last enemy to advance if that slot is empty.",
        ["Hive"] = "Adds a Bee to your hand when this card takes attack damage in Battle, even if it dies.",
        ["Leader"] = "Gives each horizontally adjacent ally in Battle one extra attack.",
        ["Mighty Leap"] = "Blocks Flying attacks in this lane.",
        ["Runner"] = "Starts moving right. After attacking, moves one slot in its current direction. At the edge or if blocked by an ally, stays put and reverses.",
        ["Spikes"] = "Deals one damage back when hit by an attack that deals damage, even if this card dies.",
        ["Split Strike"] = "Attacks diagonally left, then right. Skips lanes off the board. If the attacker dies after the first strike, the second is skipped.",
        ["Stinky"] = "Reduces the opposing Battle card's attack by one, to a minimum of zero.",
        ["Unkillable"] = "Returns to its owner's hand when it dies in Battle, including when sacrificed there.",
        ["Worthy Sacrifice"] = "Provides three blood when sacrificed in Battle and one blood in Fog."
    };
}
