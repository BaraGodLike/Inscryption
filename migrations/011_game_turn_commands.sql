-- Acquire the game row lock and validate the stage for the rest of the command.
CREATE OR REPLACE FUNCTION fn_game_lock_open_stage(p_game_id INTEGER, p_expected_stage INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_game games%ROWTYPE;
BEGIN
    SELECT * INTO v_game FROM games WHERE id = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
    END IF;
    IF v_game.current_stage IS DISTINCT FROM p_expected_stage THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_STAGE';
    END IF;
    IF v_game.end_of_stage IS NOT NULL AND v_game.end_of_stage <= clock_timestamp() THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='STAGE_EXPIRED';
    END IF;
END;
$$;

-- Immediately resolve any Draw stage with fewer than two available sources.
CREATE OR REPLACE FUNCTION sp_game_resolve_forced_draws(p_game_id INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_game games%ROWTYPE;
    v_player_id INTEGER;
BEGIN
    LOOP
        SELECT * INTO v_game FROM games WHERE id = p_game_id FOR UPDATE;
        EXIT WHEN NOT FOUND OR v_game.current_stage NOT IN (0, 1);
        v_player_id := CASE WHEN v_game.current_stage = 0 THEN v_game.attack_id ELSE v_game.defense_id END;
        EXIT WHEN EXISTS (SELECT 1 FROM players WHERE id = v_player_id AND squirrels > 0)
              AND EXISTS (SELECT 1 FROM deck_cards WHERE player_id = v_player_id);
        PERFORM * FROM sp_game_auto_resolve_stage(p_game_id);
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION sp_game_draw_card_timed(p_game_id INTEGER, p_user_id INTEGER, p_stage INTEGER, p_deck VARCHAR)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    PERFORM fn_game_lock_open_stage(p_game_id, p_stage);
    PERFORM * FROM sp_game_draw_card(p_game_id, p_user_id, p_deck);
    PERFORM sp_game_resolve_forced_draws(p_game_id);
END;
$$;

CREATE OR REPLACE FUNCTION sp_game_finish_play_timed(p_game_id INTEGER, p_user_id INTEGER, p_stage INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    PERFORM fn_game_lock_open_stage(p_game_id, p_stage);
    PERFORM * FROM sp_game_finish_play_stage(p_game_id, p_user_id);
END;
$$;
