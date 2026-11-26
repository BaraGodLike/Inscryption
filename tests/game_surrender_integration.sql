\set ON_ERROR_STOP on
-- Run against a disposable database after tables.sql and development_seed.sql.
BEGIN;
DO $$
DECLARE
    first_user INTEGER; second_user INTEGER; outsider INTEGER; game INTEGER;
    result RECORD; denied BOOLEAN := FALSE; already_ended BOOLEAN := FALSE;
BEGIN
    first_user := sp_auth_register('__test_surr_a', 'test', decode(repeat('31', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day');
    second_user := sp_auth_register('__test_surr_b', 'test', decode(repeat('32', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day');
    outsider := sp_auth_register('__test_surr_c', 'test', decode(repeat('33', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day');
    PERFORM sp_lobby_create_public_safe(first_user, NULL, NULL);
    PERFORM sp_lobby_join_public_safe(first_user, second_user);
    PERFORM * FROM sp_lobby_set_ready(first_user, first_user, TRUE);
    PERFORM * FROM sp_lobby_set_ready(first_user, second_user, TRUE);
    SELECT game_id INTO game FROM sp_game_start_from_lobby(first_user, first_user);
    BEGIN
        PERFORM * FROM sp_game_surrender(game, outsider);
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'NOT_GAME_PLAYER' THEN RAISE; END IF;
        denied := TRUE;
    END;
    IF NOT denied THEN RAISE EXCEPTION 'A non-participant could surrender'; END IF;
    SELECT * INTO result FROM sp_game_surrender(game, first_user);
    IF result.winner_user_id <> second_user OR result.winner_delta <> 25 OR result.loser_delta <> 0
       OR (SELECT rating FROM users WHERE id=first_user) <> 0
       OR (SELECT rating FROM users WHERE id=second_user) <> 25
       OR (SELECT max_rating FROM users WHERE id=second_user) <> 25
       OR EXISTS (SELECT 1 FROM games WHERE id=game) THEN
        RAISE EXCEPTION 'Surrender result or cleanup is incorrect';
    END IF;
    BEGIN
        PERFORM * FROM sp_game_surrender(game, first_user);
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'GAME_NOT_FOUND' THEN RAISE; END IF;
        already_ended := TRUE;
    END;
    IF NOT already_ended THEN RAISE EXCEPTION 'A finished game was surrendered twice'; END IF;
END;
$$;
ROLLBACK;
