using Dapper;
using InscryptionBlazor.Application.Authentication;
using InscryptionBlazor.Model;
using Npgsql;

namespace InscryptionBlazor.Infrastructure.Persistence;

public sealed class PostgresAuthenticationRepository(NpgsqlDataSource database) : IAuthenticationRepository
{
    public async Task<int> RegisterAsync(string nickname, string passwordHash, byte[] tokenHash, DateTime expiry)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            return await connection.ExecuteScalarAsync<int>("SELECT sp_auth_register(@nickname, @passwordHash, @tokenHash, @expiry)",
                new { nickname, passwordHash, tokenHash, expiry });
        }
        catch (PostgresException ex) when (ex.MessageText == "NICKNAME_TAKEN" || (ex.SqlState == "23505" && ex.ConstraintName == "users_nickname_key"))
        {
            throw new NicknameTakenException();
        }
    }

    public async Task<StoredCredentials?> FindCredentialsAsync(string nickname)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            return await connection.QuerySingleAsync<StoredCredentials>(
                "SELECT user_id AS UserId, password_hash AS PasswordHash FROM fn_auth_get_credentials(@nickname)", new { nickname });
        }
        catch (PostgresException ex) when (ex.MessageText == "USER_NOT_FOUND") { return null; }
    }

    public async Task CreateSessionAsync(int userId, byte[] tokenHash, DateTime expiry)
    {
        await using var connection = await database.OpenConnectionAsync();
        await connection.ExecuteAsync("SELECT sp_auth_create_refresh_session(@userId, @tokenHash, @expiry)", new { userId, tokenHash, expiry });
    }

    public async Task<(int UserId, string Nickname)?> RotateSessionAsync(byte[] oldHash, byte[] newHash, DateTime expiry)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            await using var transaction = await connection.BeginTransactionAsync();
            var userId = await connection.ExecuteScalarAsync<int>("SELECT sp_auth_rotate_refresh_token(@oldHash, @newHash, @expiry)",
                new { oldHash, newHash, expiry }, transaction);
            var nickname = await connection.QuerySingleAsync<string>("SELECT nickname FROM fn_user_get_profile(@userId)", new { userId }, transaction);
            await transaction.CommitAsync();
            return (userId, nickname);
        }
        catch (PostgresException ex) when (ex.MessageText is "INVALID_REFRESH_TOKEN" or "REFRESH_TOKEN_REVOKED" or "REFRESH_TOKEN_EXPIRED") { return null; }
    }

    public async Task RevokeSessionAsync(byte[] tokenHash)
    {
        try
        {
            await using var connection = await database.OpenConnectionAsync();
            await connection.ExecuteAsync("SELECT sp_auth_revoke_refresh_token(@tokenHash)", new { tokenHash });
        }
        catch (PostgresException ex) when (ex.MessageText == "INVALID_REFRESH_TOKEN") { }
    }
}
