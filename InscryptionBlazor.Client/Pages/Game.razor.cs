using InscryptionBlazor.Client.Services;
using InscryptionBlazor.Model;

namespace InscryptionBlazor.Client.Pages;

public partial class Game
{
    private const int MinimumReplayStepMilliseconds = 95;
    private const double ReplaySlowdown = 1.5;
    private readonly Dictionary<CombatSlotDto, GameCardDto> replayBoard = new();
    private readonly HashSet<Guid> seenReplays = [];
    private CombatReplayDto? activeReplay;
    private CancellationTokenSource? replayCancellation;
    private CombatStepDto? replayStep;
    private bool replaySyncing;
    private int replayScales, replayVersion, replayStepNumber, stepMilliseconds;
    private int? finalScales;
    private string? ReplayTiming => activeReplay is null ? null : $"--combat-duration:{stepMilliseconds}ms";
    private int PlayerScales
    {
        get
        {
            if (game is null) return 0;
            var position = activeReplay is null ? finalScales ?? game.ScalesPosition : replayScales;
            // The server's positive direction belongs to the lower user ID.
            if (game.Me.UserId > game.Opponent.UserId) position = -position;
            return position;
        }
    }

    private string ScalesTiltStyle
    {
        get
        {
            var angle = PlayerScales switch
            {
                >= 5 => -23,
                >= 3 => -15,
                > 0 => -7,
                <= -5 => 23,
                <= -3 => 15,
                < 0 => 7,
                _ => 0
            };
            return $"--scales-angle:{angle}deg";
        }
    }

    private Task OnRoundResolved(int id, CombatReplayDto replay) => id == GameId
        ? InvokeAsync(() => { _ = PlayReplay(replay); })
        : Task.CompletedTask;

    private async Task PlayReplay(CombatReplayDto replay)
    {
        if (disposed || game is null || result is not null || !seenReplays.Add(replay.Id)) return;
        CancelReplay();
        var steps = replay.Steps.Length;
        var availablePerStep = replay.NextDeadline is DateTime deadline && steps > 0
            ? ((deadline.ToUniversalTime() - DateTime.UtcNow).TotalMilliseconds - 300) / steps
            : double.PositiveInfinity;
        if (steps == 0 || availablePerStep < MinimumReplayStepMilliseconds)
        {
            if (replay.Result is not null) await ShowReplayResult(replay);
            else await RefreshView();
            return;
        }

        using var cancellation = new CancellationTokenSource();
        replayCancellation = cancellation;
        activeReplay = replay;
        replayVersion++;
        replayScales = replay.Scales;
        var preferredStep = Math.Ceiling(ReplaySlowdown * Math.Clamp(3000d / steps, MinimumReplayStepMilliseconds, 250));
        stepMilliseconds = (int)Math.Min(preferredStep, availablePerStep);
        foreach (var piece in replay.Board) replayBoard[piece.Slot] = piece.Card;
        ClearSelection();
        confirmingSurrender = false;
        try
        {
            foreach (var step in replay.Steps)
            {
                replayStep = step;
                replayStepNumber++;
                ApplyReplayStep(step);
                StateHasChanged();
                await Task.Delay(stepMilliseconds, cancellation.Token);
                if (step.TargetHp == 0 && step.Target is { } target) replayBoard.Remove(target);
            }
            await SkipReplay();
        }
        catch (OperationCanceledException) when (cancellation.IsCancellationRequested) { }
    }

    private void ApplyReplayStep(CombatStepDto step)
    {
        if (step.Scales is int scales) replayScales = scales;
        if (step.Card is { } card) replayBoard[step.Source] = card;
        if (step.Target is not { } target) return;
        if ((step.Kind is "move" or "guard") && replayBoard.Remove(step.Source, out var moving))
            replayBoard[target] = moving;
        else if (step.TargetHp is int hp && replayBoard.TryGetValue(target, out var hit))
            replayBoard[target] = hit with { Hp = hp };
    }

    private CombatReplayDto? CancelReplay()
    {
        var replay = activeReplay;
        activeReplay = null;
        replayStep = null;
        replayBoard.Clear();
        replayCancellation?.Cancel();
        replayCancellation = null;
        return replay;
    }

    private async Task SkipReplay()
    {
        if (activeReplay is null) return;
        replaySyncing = true;
        var replay = CancelReplay();
        try
        {
            if (replay?.Result is not null) await ShowReplayResult(replay);
            else await RefreshView();
        }
        finally
        {
            replaySyncing = false;
            if (!disposed) StateHasChanged();
        }
    }

    private Task ShowReplayResult(CombatReplayDto replay)
    {
        finalScales = replay.Steps.LastOrDefault(step => step.Scales.HasValue)?.Scales ?? replay.Scales;
        return ShowResult(replay.Result!);
    }

    private Task OnConnectionRestored() => InvokeAsync(() => activeReplay is null ? RefreshView() : SkipReplay());

    private GameCardDto? ReadBoardCard(CombatSlotDto slot)
    {
        if (activeReplay is not null) return replayBoard.GetValueOrDefault(slot);
        if (game is null) return null;
        var isMine = slot.UserId == game.Me.UserId;
        return game.Board.FirstOrDefault(c => c.IsMine == isMine && c.Row == slot.Row && c.Column == slot.Column)?.Card;
    }

    private GameBoardCardDto? DisplayCard(BoardRow row, CombatSlotDto slot)
    {
        if (game is null || ReadBoardCard(slot) is not { } card) return null;

        if (row.Row == 1)
        {
            var oppositeUser = row.IsMine ? game.Opponent.UserId : game.Me.UserId;
            var damage = BattleDamage.Calculate(card.Damage, card.Abilities, slot.Column,
                column => ReadBoardCard(slot with { Column = column })?.Abilities,
                ReadBoardCard(slot with { UserId = oppositeUser })?.Abilities);
            if (damage != card.Damage) card = card with { Damage = damage };
        }

        return new GameBoardCardDto(row.IsMine, slot.Row, slot.Column, card);
    }

    private string? ReplayEffect(CombatSlotDto slot)
    {
        if (replayStep is not { } step) return null;
        if (step.Kind is "move" or "guard") return step.Target == slot ? "combat-move" : null;
        if (step.Target == slot) return step.TargetHp == 0 ? "combat-fall" : "combat-hit";
        if (step.Source != slot) return null;
        return step.Kind switch
        {
            "evolve" => "combat-evolve",
            "turn" => null,
            _ => "combat-attack"
        };
    }

    private string? MovementStyle(CombatSlotDto slot)
    {
        if (replayStep is not { Kind: "move" or "guard", Target: { } target } step || target != slot) return null;
        int VisualRow(CombatSlotDto cell) => cell.UserId == game?.Me.UserId ? 3 - cell.Row : cell.Row;
        var from = VisualRow(step.Source);
        var to = VisualRow(target);
        var divider = (from >= 2 ? 1 : 0) - (to >= 2 ? 1 : 0);
        return $"--combat-x:{step.Source.Column - target.Column};--combat-y:{from - to};--combat-divider:{divider}";
    }
}
