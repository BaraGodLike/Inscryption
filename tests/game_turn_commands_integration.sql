\set ON_ERROR_STOP on
-- Run after docker/init.sql on a test database. Fixtures roll back.
BEGIN;
DO $$
DECLARE
    attacker_user INTEGER;
    defender_user INTEGER;
    game INTEGER;
    attacker INTEGER;
    defender INTEGER;
    saved_remaining INTERVAL;
    resumed_deadline TIMESTAMPTZ;
BEGIN
    attacker_user := sp_auth_register('__turn_host', 'test', decode(repeat('41', 32), 'hex'), now() + interval '1 day');
    defender_user := sp_auth_register('__turn_guest', 'test', decode(repeat('42', 32), 'hex'), now() + interval '1 day');
    PERFORM sp_lobby_create_public_safe(attacker_user, 60, 60);
    PERFORM sp_lobby_join_public_safe(attacker_user, defender_user);
    PERFORM * FROM sp_lobby_set_ready(attacker_user, attacker_user, TRUE);
    PERFORM * FROM sp_lobby_set_ready(attacker_user, defender_user, TRUE);
    SELECT game_id, attack_player_id, defense_player_id INTO game, attacker, defender
    FROM sp_game_start_from_lobby(attacker_user, attacker_user);

    UPDATE games SET end_of_stage = clock_timestamp() + interval '20 seconds' WHERE id = game;
    PERFORM sp_game_set_stage_paused(game, TRUE);
    SELECT paused_remaining INTO saved_remaining FROM games WHERE id = game;
    IF saved_remaining IS NULL OR saved_remaining NOT BETWEEN interval '19 seconds' AND interval '20 seconds'
       OR (SELECT end_of_stage IS NOT NULL FROM games WHERE id = game) THEN
        RAISE EXCEPTION 'Pausing did not save the remaining turn time';
    END IF;
    PERFORM sp_game_set_stage_paused(game, TRUE);
    IF (SELECT paused_remaining FROM games WHERE id = game) IS DISTINCT FROM saved_remaining THEN
        RAISE EXCEPTION 'Repeated pause changed the saved time';
    END IF;
    BEGIN
        PERFORM sp_game_play_card_timed(game, attacker_user, 0, 0, ARRAY[]::INTEGER[]);
        RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='A paused game accepted a play command';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'GAME_PAUSED' THEN RAISE; END IF;
    END;
    resumed_deadline := sp_game_set_stage_paused(game, FALSE);
    IF resumed_deadline - clock_timestamp() NOT BETWEEN saved_remaining - interval '1 second' AND saved_remaining
       OR sp_game_set_stage_paused(game, FALSE) IS DISTINCT FROM resumed_deadline THEN
        RAISE EXCEPTION 'Resuming reset the turn timer';
    END IF;
    UPDATE games SET end_of_stage = NULL WHERE id = game;
    PERFORM sp_game_set_stage_paused(game, TRUE);
    IF (SELECT paused_at IS NULL FROM games WHERE id = game) THEN
        RAISE EXCEPTION 'An unlimited turn was not marked paused';
    END IF;
    IF sp_game_set_stage_paused(game, FALSE) IS NOT NULL THEN
        RAISE EXCEPTION 'Resuming an unlimited turn added a timer';
    END IF;

    BEGIN
        PERFORM sp_game_finish_play_timed(game, defender_user, 2);
        RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='Opponent could finish the turn';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'NOT_CURRENT_PLAYER' THEN RAISE; END IF;
    END;
    PERFORM sp_game_finish_play_timed(game, attacker_user, 2);
    BEGIN
        PERFORM sp_game_finish_play_timed(game, defender_user, 2);
        RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='An outdated command advanced the stage';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'INVALID_STAGE' THEN RAISE; END IF;
    END;
    PERFORM sp_game_finish_play_timed(game, defender_user, 3);
    IF (SELECT current_stage FROM games WHERE id = game) <> 4 THEN
        RAISE EXCEPTION 'Finish did not advance to movement';
    END IF;

    -- Set up Draw directly to exercise the timed commands at the SQL layer.
    UPDATE games SET current_stage = 0, end_of_stage = clock_timestamp() - interval '1 second' WHERE id = game;
    BEGIN
        PERFORM sp_game_draw_card_timed(game, attacker_user, 0, 'MAIN');
        RAISE EXCEPTION USING ERRCODE='P0002', MESSAGE='An expired draw was accepted';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'STAGE_EXPIRED' THEN RAISE; END IF;
    END;
    UPDATE games SET end_of_stage = clock_timestamp() + interval '1 minute' WHERE id = game;
    DELETE FROM deck_cards WHERE player_id = defender;
    PERFORM sp_game_draw_card_timed(game, attacker_user, 0, 'MAIN');
    IF (SELECT current_stage FROM games WHERE id = game) <> 2
       OR (SELECT count(*) FROM hand_cards WHERE player_id = attacker) <> 5
       OR (SELECT count(*) FROM deck_cards WHERE player_id = attacker) <> 1
       OR (SELECT count(*) FROM hand_cards WHERE player_id = defender) <> 5
       OR (SELECT squirrels FROM players WHERE id = defender) <> 5 THEN
        RAISE EXCEPTION 'Manual draw or forced draw did not apply exactly once';
    END IF;

    UPDATE games SET current_stage = 1 WHERE id = game;
    UPDATE players SET squirrels = 0 WHERE id = defender;
    PERFORM sp_game_resolve_forced_draws(game);
    IF (SELECT current_stage FROM games WHERE id = game) <> 2
       OR (SELECT count(*) FROM hand_cards WHERE player_id = defender) <> 5 THEN
        RAISE EXCEPTION 'Empty draw did not advance without adding a card';
    END IF;

    UPDATE players SET squirrels = 0 WHERE id = attacker;
    UPDATE games SET current_stage = 0, end_of_stage = clock_timestamp() - interval '1 second' WHERE id = game;
    PERFORM * FROM sp_game_auto_resolve_stage(game);
    IF (SELECT current_stage FROM games WHERE id = game) <> 1
       OR (SELECT count(*) FROM hand_cards WHERE player_id = attacker) <> 6
       OR EXISTS (SELECT 1 FROM deck_cards WHERE player_id = attacker) THEN
        RAISE EXCEPTION 'Automatic draw with no squirrels did not take exactly one main deck card';
    END IF;
END;
$$;
ROLLBACK;
