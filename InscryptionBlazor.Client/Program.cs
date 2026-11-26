using InscryptionBlazor.Client.Services;
using Microsoft.AspNetCore.Components.WebAssembly.Hosting;

var builder = WebAssemblyHostBuilder.CreateDefault(args);
builder.Services.AddScoped(_ => new HttpClient { BaseAddress = new Uri(builder.HostEnvironment.BaseAddress) });
builder.Services.AddScoped<AuthClient>();
builder.Services.AddScoped<DashboardClient>();
builder.Services.AddScoped<RewardClient>();
builder.Services.AddScoped<LobbyClient>();
builder.Services.AddScoped<LobbyRealtime>();
builder.Services.AddScoped<GameClient>();
await builder.Build().RunAsync();
