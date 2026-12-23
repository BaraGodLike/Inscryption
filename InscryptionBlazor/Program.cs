using InscryptionBlazor.Components;
using InscryptionBlazor.Application.Authentication;
using InscryptionBlazor.Application.Dashboard;
using InscryptionBlazor.Application.Lobbies;
using InscryptionBlazor.Application.Games;
using InscryptionBlazor.Infrastructure.Authentication;
using InscryptionBlazor.Infrastructure.Persistence;
using InscryptionBlazor.Infrastructure.Realtime;
using System.Text;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);

var connectionString = builder.Configuration.GetConnectionString("Inscryption");
if (string.IsNullOrWhiteSpace(connectionString) && !string.IsNullOrWhiteSpace(builder.Configuration["Database:Host"]))
{
    connectionString = new NpgsqlConnectionStringBuilder
    {
        Host = builder.Configuration["Database:Host"],
        Port = builder.Configuration.GetValue("Database:Port", 5432),
        Database = builder.Configuration["Database:Name"],
        Username = builder.Configuration["Database:User"],
        Password = builder.Configuration["Database:Password"]
    }.ConnectionString;
}
var jwtKey = builder.Configuration["Jwt:SigningKey"];
if (string.IsNullOrWhiteSpace(connectionString) || string.IsNullOrWhiteSpace(jwtKey) || Encoding.UTF8.GetByteCount(jwtKey) < 32)
    throw new InvalidOperationException("Configure ConnectionStrings:Inscryption and Jwt:SigningKey (at least 32 UTF-8 bytes).");

builder.Services.AddSingleton(NpgsqlDataSource.Create(connectionString));
builder.Services.AddSingleton<IPasswordHasher<string>, PasswordHasher<string>>();
builder.Services.AddScoped<IAuthenticationRepository, PostgresAuthenticationRepository>();
builder.Services.AddScoped<ITokenIssuer, JwtTokenIssuer>();
builder.Services.AddScoped<AuthenticationService>();
builder.Services.AddScoped<IDashboardRepository, PostgresDashboardRepository>();
builder.Services.AddScoped<DashboardService>();
builder.Services.AddScoped<InscryptionBlazor.Application.Rewards.IRewardRepository, PostgresRewardRepository>();
builder.Services.AddScoped<ILobbyRepository, PostgresLobbyRepository>();
builder.Services.AddScoped<LobbyService>();
builder.Services.AddScoped<IGameViewRepository, PostgresGameViewRepository>();
builder.Services.AddScoped<GameViewService>();
builder.Services.AddScoped<IGameCommandRepository, PostgresGameCommandRepository>();
builder.Services.AddScoped<GameCommandService>();
builder.Services.AddSingleton<PostgresGameLifecycle>();
builder.Services.AddHostedService<GameStageWorker>();
builder.Services.AddMemoryCache();
builder.Services.AddSingleton<IInvitationStore, MemoryInvitationStore>();
builder.Services.AddControllers();
builder.Services.AddOpenApi(options =>
{
    const string bearer = JwtBearerDefaults.AuthenticationScheme;
    options.ShouldInclude = description => description.RelativePath?.StartsWith("api/", StringComparison.Ordinal) == true;
    options.AddDocumentTransformer((document, _, _) =>
    {
        document.Info.Title = "Inscryption API";
        document.Components ??= new OpenApiComponents();
        document.Components.SecuritySchemes ??= new Dictionary<string, IOpenApiSecurityScheme>();
        document.Components.SecuritySchemes[bearer] = new OpenApiSecurityScheme
        {
            Type = SecuritySchemeType.Http,
            Scheme = "bearer",
            BearerFormat = "JWT"
        };
        return Task.CompletedTask;
    });
    options.AddOperationTransformer((operation, context, _) =>
    {
        var metadata = context.Description.ActionDescriptor.EndpointMetadata;
        if (metadata.OfType<IAuthorizeData>().Any() && !metadata.OfType<IAllowAnonymous>().Any())
        {
            operation.Security ??= [];
            operation.Security.Add(new OpenApiSecurityRequirement
            {
                [new OpenApiSecuritySchemeReference(bearer, context.Document)] = []
            });
        }
        return Task.CompletedTask;
    });
});
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(options =>
{
    options.Events = new JwtBearerEvents
    {
        OnMessageReceived = context =>
        {
            if (context.Request.Path.StartsWithSegments("/hubs/lobby"))
                context.Token = context.Request.Query["access_token"];
            return Task.CompletedTask;
        }
    };
    options.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = false,
        ValidateAudience = false,
        ValidateIssuerSigningKey = true,
        IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtKey)),
        ValidateLifetime = true,
        ClockSkew = TimeSpan.FromSeconds(30)
    };
});
builder.Services.AddAuthorization();
builder.Services.AddSignalR();
builder.Services.AddSingleton<GamePresence>();

// Add services to the container.
builder.Services.AddRazorComponents()
    .AddInteractiveWebAssemblyComponents();

var app = builder.Build();

// Configure the HTTP request pipeline.
if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Error", createScopeForErrors: true);
    // The default HSTS value is 30 days. You may want to change this for production scenarios, see https://aka.ms/aspnetcore-hsts.
    app.UseHsts();
}

app.UseStatusCodePagesWithReExecute("/not-found", createScopeForStatusCodePages: true);
app.UseHttpsRedirection();
app.UseSwaggerUI(options => options.SwaggerEndpoint("./v1/swagger.json", "Inscryption API v1"));

app.UseAuthentication();
app.UseAuthorization();

app.UseAntiforgery();

app.MapStaticAssets();
app.MapOpenApi("/swagger/{documentName}/swagger.json");
app.MapControllers();
app.MapHub<LobbyHub>("/hubs/lobby");
app.MapRazorComponents<App>()
    .AddInteractiveWebAssemblyRenderMode()
    .AddAdditionalAssemblies(typeof(InscryptionBlazor.Client._Imports).Assembly);

app.Run();
