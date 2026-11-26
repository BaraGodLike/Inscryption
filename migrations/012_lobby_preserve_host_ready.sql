CREATE OR REPLACE FUNCTION sp_lobby_join(p_host_id INTEGER, p_guest_id INTEGER)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_guest_id INTEGER;
BEGIN
    IF p_host_id = p_guest_id THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'CANNOT_JOIN_OWN_LOBBY';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM users WHERE id = p_guest_id) THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'USER_NOT_FOUND';
    END IF;

    SELECT guest_id INTO v_guest_id
    FROM lobbies
    WHERE host_id = p_host_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'LOBBY_NOT_FOUND';
    END IF;

    IF v_guest_id IS NOT NULL THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'LOBBY_FULL';
    END IF;

    IF EXISTS (SELECT 1 FROM lobbies WHERE host_id = p_guest_id OR guest_id = p_guest_id) THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'USER_ALREADY_IN_LOBBY';
    END IF;

    UPDATE lobbies
    SET guest_id = p_guest_id, guest_ready = FALSE
    WHERE host_id = p_host_id;
END;
$$;
