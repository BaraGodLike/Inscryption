-- The function's output parameter `bones` shadows players.bones in its UPDATEs.
-- Resolve SQL identifiers as columns inside this routine only; PL/pgSQL
-- assignments to the output parameter remain unchanged.
ALTER FUNCTION sp_game_play_card(INTEGER, INTEGER, INTEGER, INTEGER, INTEGER[])
    SET plpgsql.variable_conflict = 'use_column';

-- Keep deadline validation and the card play under the same game-row lock.
CREATE OR REPLACE FUNCTION sp_game_play_card_timed(
    p_game_id INTEGER, p_user_id INTEGER, p_hand_card_id INTEGER,
    p_fog_column INTEGER, p_sacrifice_ids INTEGER[]
) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_deadline TIMESTAMPTZ;
BEGIN
    SELECT end_of_stage INTO v_deadline FROM games WHERE id=p_game_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND'; END IF;
    IF v_deadline IS NOT NULL AND v_deadline <= clock_timestamp() THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='STAGE_EXPIRED';
    END IF;
    PERFORM * FROM sp_game_play_card(p_game_id, p_user_id, p_hand_card_id, p_fog_column, p_sacrifice_ids);
END;
$$;
