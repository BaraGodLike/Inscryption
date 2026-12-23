using Microsoft.AspNetCore.Components;
using Microsoft.AspNetCore.SignalR.Client;

namespace InscryptionBlazor.Client.Services;

public sealed class LobbyRealtime(AuthClient auth, NavigationManager navigation) : IAsyncDisposable
{
    private HubConnection? connection;
    private readonly SemaphoreSlim lifecycle = new(1, 1);
    private bool replaced;
    public event Func<Task>? Changed;
    public event Func<Task>? ReadyChanged;
    public event Func<int, Task>? GameStarted;
    public event Func<Task>? SessionReplaced;
    public event Func<Task>? Reconnected;
    public event Func<int, Task>? GameChanged;
    public event Func<int, CombatReplayDto, Task>? RoundResolved;
    public event Func<int, int, int, int, Task>? GameEnded;

    public async Task StartAsync()
    {
        await lifecycle.WaitAsync();
        try
        {
            if (replaced) return;
            connection ??= CreateConnection();
            if (connection.State == HubConnectionState.Disconnected) await connection.StartAsync();
        }
        finally { lifecycle.Release(); }
    }

    private HubConnection CreateConnection()
    {
        var hub = new HubConnectionBuilder()
            .WithUrl(navigation.ToAbsoluteUri("/hubs/lobby"), options =>
                options.AccessTokenProvider = async () => await auth.RestoreAsync() ? auth.AccessToken : null)
            .WithAutomaticReconnect(new RetryPolicy(() => replaced))
            .Build();
        hub.On("LobbyChanged", async () => { if (Changed is not null) await Changed.Invoke(); });
        hub.On("LobbyReadyChanged", async () => { if (ReadyChanged is not null) await ReadyChanged.Invoke(); });
        hub.On<int>("GameStarted", async id => { if (GameStarted is not null) await GameStarted.Invoke(id); });
        hub.On<int>("GameChanged", async id => { if (GameChanged is not null) await GameChanged.Invoke(id); });
        hub.On<int, CombatReplayDto>("RoundResolved", async (id, replay) => { if (RoundResolved is not null) await RoundResolved.Invoke(id, replay); });
        hub.On<int, int, int, int>("GameEnded", async (id, winner, winnerDelta, loserDelta) => { if (GameEnded is not null) await GameEnded.Invoke(id, winner, winnerDelta, loserDelta); });
        hub.On("SessionReplaced", async () => { replaced = true; if (SessionReplaced is not null) await SessionReplaced.Invoke(); });
        hub.Reconnected += async _ => { if (Reconnected is not null) await Reconnected.Invoke(); };
        return hub;
    }

    public async ValueTask DisposeAsync()
    {
        await lifecycle.WaitAsync();
        try
        {
            if (connection is not null) await connection.DisposeAsync();
            connection = null;
            replaced = false;
        }
        finally { lifecycle.Release(); }
    }
    private sealed class RetryPolicy(Func<bool> isReplaced) : IRetryPolicy
    {
        public TimeSpan? NextRetryDelay(RetryContext retryContext) => isReplaced() ? null : TimeSpan.FromSeconds(5);
    }
}
