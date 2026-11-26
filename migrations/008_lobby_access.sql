-- Serialize a user's create/join attempts across host and guest roles.
-- Private invitations will use a separate authorized path when implemented.
CREATE OR REPLACE FUNCTION sp_lobby_create_public_safe(
    p_user_id INTEGER, p_draw_seconds INTEGER, p_play_seconds INTEGER
) RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    IF (p_draw_seconds IS NOT NULL AND p_draw_seconds NOT BETWEEN 1 AND 1800)
       OR (p_play_seconds IS NOT NULL AND p_play_seconds NOT BETWEEN 1 AND 1800) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_TIMEOUT';
    END IF;
    PERFORM pg_advisory_xact_lock(101534, p_user_id);
    PERFORM * FROM sp_lobby_create(p_user_id, FALSE, p_draw_seconds, p_play_seconds);
END;
$$;

CREATE OR REPLACE FUNCTION sp_lobby_join_public_safe(p_host_id INTEGER, p_user_id INTEGER)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_private BOOLEAN;
BEGIN
    PERFORM pg_advisory_xact_lock(101534, p_user_id);
    SELECT is_closed INTO v_private FROM lobbies WHERE host_id=p_host_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND';
    END IF;
    IF v_private THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='PRIVATE_LOBBY';
    END IF;
    PERFORM sp_lobby_join(p_host_id, p_user_id);
END;
$$;

CREATE OR REPLACE FUNCTION fn_lobby_get_for_user(p_user_id INTEGER)
RETURNS TABLE(host_id INTEGER, host_nickname VARCHAR, guest_id INTEGER, guest_nickname VARCHAR,
              is_closed BOOLEAN, draw_seconds INTEGER, play_seconds INTEGER,
              host_ready BOOLEAN, guest_ready BOOLEAN)
LANGUAGE sql STABLE AS $$
    SELECT l.host_id, h.nickname, l.guest_id, g.nickname, l.is_closed,
           l.sec_to_take_card, l.sec_to_set_up_card, l.host_ready, l.guest_ready
    FROM lobbies l JOIN users h ON h.id=l.host_id
    LEFT JOIN users g ON g.id=l.guest_id
    WHERE l.host_id=p_user_id OR l.guest_id=p_user_id;
$$;
