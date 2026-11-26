-- A non-secret generation identifies a lobby incarnation. Invitation secrets
-- remain only in application memory; recreating a lobby changes its generation.
ALTER TABLE lobbies ADD COLUMN IF NOT EXISTS lobby_generation UUID NOT NULL DEFAULT gen_random_uuid();

CREATE OR REPLACE FUNCTION sp_lobby_create_private_safe(p_user_id INTEGER, p_draw_seconds INTEGER, p_play_seconds INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    IF (p_draw_seconds IS NOT NULL AND p_draw_seconds NOT BETWEEN 1 AND 1800)
       OR (p_play_seconds IS NOT NULL AND p_play_seconds NOT BETWEEN 1 AND 1800) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_TIMEOUT';
    END IF;
    PERFORM pg_advisory_xact_lock(101534, p_user_id);
    PERFORM * FROM sp_lobby_create(p_user_id, TRUE, p_draw_seconds, p_play_seconds);
END;
$$;

CREATE OR REPLACE FUNCTION fn_lobby_invite_generation(p_host_id INTEGER)
RETURNS UUID LANGUAGE sql STABLE AS $$
    SELECT lobby_generation FROM lobbies WHERE host_id=p_host_id AND is_closed;
$$;

CREATE OR REPLACE FUNCTION sp_lobby_join_invited_safe(p_host_id INTEGER, p_user_id INTEGER, p_generation UUID)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_lobby lobbies%ROWTYPE;
BEGIN
    PERFORM pg_advisory_xact_lock(101534, p_user_id);
    SELECT * INTO v_lobby FROM lobbies WHERE host_id=p_host_id FOR UPDATE;
    IF NOT FOUND OR NOT v_lobby.is_closed OR v_lobby.lobby_generation <> p_generation THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_INVITATION';
    END IF;
    PERFORM sp_lobby_join(p_host_id, p_user_id);
END;
$$;

CREATE OR REPLACE FUNCTION sp_lobby_update_settings_safe(
    p_host_id INTEGER, p_requester_id INTEGER, p_is_closed BOOLEAN,
    p_draw_seconds INTEGER, p_play_seconds INTEGER
) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_was_private BOOLEAN;
BEGIN
    IF (p_draw_seconds IS NOT NULL AND p_draw_seconds NOT BETWEEN 1 AND 1800)
       OR (p_play_seconds IS NOT NULL AND p_play_seconds NOT BETWEEN 1 AND 1800) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_TIMEOUT';
    END IF;
    SELECT is_closed INTO v_was_private FROM lobbies WHERE host_id=p_host_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND'; END IF;
    PERFORM sp_lobby_update_settings(p_host_id, p_requester_id, p_is_closed, p_draw_seconds, p_play_seconds);
    IF v_was_private IS DISTINCT FROM p_is_closed THEN
        UPDATE lobbies SET lobby_generation=gen_random_uuid() WHERE host_id=p_host_id;
    END IF;
END;
$$;
