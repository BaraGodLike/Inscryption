ALTER TABLE games
    ADD COLUMN IF NOT EXISTS paused_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS paused_remaining INTERVAL;

CREATE OR REPLACE FUNCTION fn_stage_deadline(
    p_stage INTEGER, p_max_time_take INTEGER, p_max_time_set INTEGER
) RETURNS TIMESTAMPTZ LANGUAGE sql VOLATILE AS $$
    SELECT clock_timestamp() + make_interval(secs => CASE
        WHEN p_stage IN (0, 1) THEN p_max_time_take
        WHEN p_stage IN (2, 3) THEN p_max_time_set
    END);
$$;

CREATE OR REPLACE FUNCTION sp_game_set_stage_paused(p_game_id INTEGER, p_paused BOOLEAN)
RETURNS TIMESTAMPTZ LANGUAGE plpgsql AS $$
DECLARE
    v_game games%ROWTYPE;
    v_now TIMESTAMPTZ;
BEGIN
    SELECT * INTO v_game FROM games WHERE id = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'GAME_NOT_FOUND';
    END IF;
    IF p_paused = (v_game.paused_at IS NOT NULL) THEN
        RETURN v_game.end_of_stage;
    END IF;

    v_now := clock_timestamp();
    IF p_paused THEN
        UPDATE games
        SET paused_at = v_now,
            paused_remaining = CASE WHEN end_of_stage IS NOT NULL
                THEN GREATEST(end_of_stage - v_now, INTERVAL '0') END,
            end_of_stage = NULL
        WHERE id = p_game_id;
        RETURN NULL;
    END IF;

    UPDATE games
    SET end_of_stage = v_now + v_game.paused_remaining,
        paused_at = NULL, paused_remaining = NULL
    WHERE id = p_game_id;
    RETURN v_now + v_game.paused_remaining;
END;
$$;

CREATE OR REPLACE FUNCTION fn_game_lock_open_stage(p_game_id INTEGER, p_expected_stage INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_game games%ROWTYPE;
BEGIN
    SELECT * INTO v_game FROM games WHERE id = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'GAME_NOT_FOUND';
    END IF;
    IF v_game.paused_at IS NOT NULL THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'GAME_PAUSED';
    END IF;
    IF p_expected_stage IS NOT NULL AND v_game.current_stage <> p_expected_stage THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_STAGE';
    END IF;
    IF v_game.end_of_stage <= clock_timestamp() THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'STAGE_EXPIRED';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION sp_game_play_card_timed(
    p_game_id INTEGER, p_user_id INTEGER, p_hand_card_id INTEGER,
    p_fog_column INTEGER, p_sacrifice_ids INTEGER[]
) RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    PERFORM fn_game_lock_open_stage(p_game_id, NULL);
    PERFORM * FROM sp_game_play_card(p_game_id, p_user_id, p_hand_card_id, p_fog_column, p_sacrifice_ids);
END;
$$;
