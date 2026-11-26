-- 10.
CREATE OR REPLACE FUNCTION fn_lobby_get_public()
RETURNS TABLE(
    host_id INTEGER,
    host_nickname VARCHAR(16),
    host_rating INTEGER,
    guest_id INTEGER,
    sec_to_take_card INTEGER,
    sec_to_set_up_card INTEGER,
    host_ready BOOLEAN,
    guest_ready BOOLEAN
)
LANGUAGE sql
STABLE
AS $$
SELECT
    l.host_id,u.nickname,u.rating,l.guest_id,
    l.sec_to_take_card,l.sec_to_set_up_card,
    l.host_ready,l.guest_ready
FROM lobbies l
         JOIN users u ON u.id=l.host_id
WHERE NOT l.is_closed
  AND l.guest_id IS NULL
ORDER BY l.host_id;
$$;

-- 11.
CREATE OR REPLACE FUNCTION sp_lobby_create(
    p_host_id INTEGER,
    p_is_closed BOOLEAN,
    p_sec_to_take_card INTEGER,
    p_sec_to_set_up_card INTEGER
)
RETURNS TABLE(
    host_id INTEGER,
    guest_id INTEGER,
    is_closed BOOLEAN,
    sec_to_take_card INTEGER,
    sec_to_set_up_card INTEGER,
    host_ready BOOLEAN,
    guest_ready BOOLEAN
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE id=p_host_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

    IF (p_sec_to_take_card IS NOT NULL AND p_sec_to_take_card<=0)
       OR (p_sec_to_set_up_card IS NOT NULL AND p_sec_to_set_up_card<=0) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_TIMEOUT';
END IF;

    IF EXISTS(
        SELECT 1 FROM lobbies
        WHERE lobbies.host_id=p_host_id OR lobbies.guest_id=p_host_id
    ) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_ALREADY_IN_LOBBY';
END IF;

INSERT INTO lobbies(
    host_id,is_closed,sec_to_take_card,sec_to_set_up_card
)
VALUES(
          p_host_id,p_is_closed,p_sec_to_take_card,p_sec_to_set_up_card
      );

RETURN QUERY
SELECT
    l.host_id,l.guest_id,l.is_closed,
    l.sec_to_take_card,l.sec_to_set_up_card,
    l.host_ready,l.guest_ready
FROM lobbies l
WHERE l.host_id=p_host_id;
END;
$$;

-- 12.
CREATE OR REPLACE FUNCTION sp_lobby_join(
    p_host_id INTEGER,
    p_guest_id INTEGER
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
v_lobby lobbies%ROWTYPE;
BEGIN
    IF p_host_id=p_guest_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='CANNOT_JOIN_OWN_LOBBY';
END IF;

    IF NOT EXISTS (SELECT 1 FROM users WHERE id=p_guest_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

SELECT * INTO v_lobby
FROM lobbies
WHERE host_id=p_host_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND';
END IF;

    IF v_lobby.guest_id IS NOT NULL THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_FULL';
END IF;

    IF EXISTS(
        SELECT 1 FROM lobbies
        WHERE host_id=p_guest_id OR guest_id=p_guest_id
    ) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_ALREADY_IN_LOBBY';
END IF;

UPDATE lobbies
SET guest_id=p_guest_id,
    guest_ready=FALSE,
    host_ready=FALSE
WHERE host_id=p_host_id;
END;
$$;

-- 13.
CREATE OR REPLACE FUNCTION sp_lobby_update_settings(
    p_host_id INTEGER,
    p_requester_id INTEGER,
    p_is_closed BOOLEAN,
    p_sec_to_take_card INTEGER,
    p_sec_to_set_up_card INTEGER
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM lobbies WHERE host_id=p_host_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND';
END IF;

    IF p_requester_id<>p_host_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NOT_LOBBY_HOST';
END IF;

    IF (p_sec_to_take_card IS NOT NULL AND p_sec_to_take_card<=0)
       OR (p_sec_to_set_up_card IS NOT NULL AND p_sec_to_set_up_card<=0) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_TIMEOUT';
END IF;

UPDATE lobbies
SET is_closed=p_is_closed,
    sec_to_take_card=p_sec_to_take_card,
    sec_to_set_up_card=p_sec_to_set_up_card,
    host_ready=FALSE,
    guest_ready=FALSE
WHERE host_id=p_host_id;
END;
$$;

-- 14.
CREATE OR REPLACE FUNCTION sp_lobby_set_ready(
    p_host_id INTEGER,
    p_user_id INTEGER,
    p_is_ready BOOLEAN
)
RETURNS TABLE(
    host_ready BOOLEAN,
    guest_ready BOOLEAN,
    should_start BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
v_lobby lobbies%ROWTYPE;
BEGIN
SELECT * INTO v_lobby
FROM lobbies
WHERE host_id=p_host_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND';
END IF;

    IF p_user_id<>v_lobby.host_id
       AND p_user_id IS DISTINCT FROM v_lobby.guest_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_IN_LOBBY';
END IF;

    IF p_user_id=v_lobby.host_id THEN
UPDATE lobbies SET host_ready=p_is_ready WHERE host_id=p_host_id;
ELSE
UPDATE lobbies SET guest_ready=p_is_ready WHERE host_id=p_host_id;
END IF;

RETURN QUERY
SELECT
    l.host_ready,l.guest_ready,
    (l.guest_id IS NOT NULL AND l.host_ready AND l.guest_ready)
FROM lobbies l
WHERE l.host_id=p_host_id;
END;
$$;

-- 15.
CREATE OR REPLACE FUNCTION sp_lobby_leave(
    p_host_id INTEGER,
    p_user_id INTEGER
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
v_lobby lobbies%ROWTYPE;
BEGIN
SELECT * INTO v_lobby
FROM lobbies
WHERE host_id=p_host_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND';
END IF;

    IF p_user_id=v_lobby.host_id THEN
DELETE FROM lobbies WHERE host_id=p_host_id;
RETURN TRUE;
END IF;

    IF p_user_id IS DISTINCT FROM v_lobby.guest_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_IN_LOBBY';
END IF;

UPDATE lobbies
SET guest_id=NULL,
    guest_ready=FALSE,
    host_ready=FALSE
WHERE host_id=p_host_id;

RETURN FALSE;
END;
$$;

-- 16.
CREATE OR REPLACE FUNCTION sp_lobby_kick_guest(
    p_host_id INTEGER,
    p_requester_id INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
v_guest_id INTEGER;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM lobbies WHERE host_id=p_host_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND';
END IF;

    IF p_requester_id<>p_host_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NOT_LOBBY_HOST';
END IF;

SELECT guest_id INTO v_guest_id
FROM lobbies
WHERE host_id=p_host_id
    FOR UPDATE;

IF v_guest_id IS NULL THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NO_GUEST';
END IF;

UPDATE lobbies
SET guest_id=NULL,
    guest_ready=FALSE,
    host_ready=FALSE
WHERE host_id=p_host_id;

RETURN v_guest_id;
END;
$$;

-- 17.

