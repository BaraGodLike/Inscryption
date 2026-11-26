-- 1. Register: fixed starter deck, no randomness.
CREATE OR REPLACE FUNCTION sp_auth_register(
    p_nickname VARCHAR(32),
    p_password_hash TEXT,
    p_refresh_token_hash BYTEA,
    p_refresh_expires_at TIMESTAMPTZ
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
v_user_id INTEGER;
BEGIN
    IF EXISTS (SELECT 1 FROM users WHERE nickname = p_nickname) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NICKNAME_TAKEN';
END IF;

    IF octet_length(p_refresh_token_hash) <> 32 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_REFRESH_TOKEN_HASH';
END IF;

    IF EXISTS (SELECT 1 FROM refresh_tokens WHERE token_hash = p_refresh_token_hash) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='TOKEN_HASH_EXISTS';
END IF;

    IF (SELECT COUNT(*) FROM starter_deck) <> 6
       OR EXISTS(
            SELECT 1
            FROM starter_deck sd
            JOIN cards c ON c.id = sd.card_id
            WHERE NOT c.is_collectible
       ) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='STARTER_CARDS_UNAVAILABLE';
END IF;

INSERT INTO users(nickname,password_hash,rating,max_rating)
VALUES(p_nickname,p_password_hash,0,0)
    RETURNING id INTO v_user_id;

INSERT INTO card_instances(card_id,user_id)
SELECT card_id,v_user_id
FROM starter_deck
ORDER BY position;

INSERT INTO refresh_tokens(user_id,token_hash,expires_at)
VALUES(v_user_id,p_refresh_token_hash,p_refresh_expires_at);

RETURN v_user_id;
END;
$$;

-- 2.
CREATE OR REPLACE FUNCTION fn_auth_get_credentials(p_nickname VARCHAR(32))
RETURNS TABLE(user_id INTEGER, password_hash TEXT)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE nickname=p_nickname) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

RETURN QUERY
SELECT u.id,u.password_hash
FROM users u
WHERE u.nickname=p_nickname;
END;
$$;

-- 3.
CREATE OR REPLACE FUNCTION sp_auth_create_refresh_session(
    p_user_id INTEGER,
    p_token_hash BYTEA,
    p_expires_at TIMESTAMPTZ
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE id=p_user_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;
    IF octet_length(p_token_hash)<>32 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_REFRESH_TOKEN_HASH';
END IF;
    IF EXISTS (SELECT 1 FROM refresh_tokens WHERE token_hash=p_token_hash) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='TOKEN_HASH_EXISTS';
END IF;

INSERT INTO refresh_tokens(user_id,token_hash,expires_at)
VALUES(p_user_id,p_token_hash,p_expires_at);
END;
$$;

-- 4.
CREATE OR REPLACE FUNCTION sp_auth_rotate_refresh_token(
    p_old_token_hash BYTEA,
    p_new_token_hash BYTEA,
    p_new_expires_at TIMESTAMPTZ
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
v_token refresh_tokens%ROWTYPE;
BEGIN
SELECT * INTO v_token
FROM refresh_tokens
WHERE token_hash=p_old_token_hash
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_REFRESH_TOKEN';
END IF;
    IF v_token.revoked_at IS NOT NULL THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='REFRESH_TOKEN_REVOKED';
END IF;
    IF v_token.expires_at<=CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='REFRESH_TOKEN_EXPIRED';
END IF;
    IF octet_length(p_new_token_hash)<>32 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_REFRESH_TOKEN_HASH';
END IF;
    IF EXISTS (SELECT 1 FROM refresh_tokens WHERE token_hash=p_new_token_hash) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='TOKEN_HASH_EXISTS';
END IF;

UPDATE refresh_tokens
SET revoked_at=CURRENT_TIMESTAMP
WHERE id=v_token.id;

INSERT INTO refresh_tokens(user_id,token_hash,expires_at)
VALUES(v_token.user_id,p_new_token_hash,p_new_expires_at);

RETURN v_token.user_id;
END;
$$;

-- 5.
CREATE OR REPLACE FUNCTION sp_auth_revoke_refresh_token(p_token_hash BYTEA)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM refresh_tokens WHERE token_hash=p_token_hash) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_REFRESH_TOKEN';
END IF;

UPDATE refresh_tokens
SET revoked_at=COALESCE(revoked_at,CURRENT_TIMESTAMP)
WHERE token_hash=p_token_hash;
END;
$$;

-- 6.
CREATE OR REPLACE FUNCTION fn_user_get_profile(p_user_id INTEGER)
RETURNS TABLE(
    nickname VARCHAR(16),
    rating INTEGER,
    max_rating INTEGER,
    last_award_id INTEGER
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE id=p_user_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

RETURN QUERY
SELECT u.nickname,u.rating,u.max_rating,u.last_award_id
FROM users u
WHERE u.id=p_user_id;
END;
$$;

-- 7. One row per card ability; cards without abilities still return one row.
CREATE OR REPLACE FUNCTION fn_user_get_cards(p_user_id INTEGER)
RETURNS TABLE(
    card_instance_id INTEGER,
    card_id INTEGER,
    card_name VARCHAR(32),
    damage INTEGER,
    hp SMALLINT,
    cost SMALLINT,
    type_cost card_cost_type,
    rarity SMALLINT,
    ability_id INTEGER,
    ability_name VARCHAR(32),
    ability_description TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE id=p_user_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

RETURN QUERY
SELECT
    ci.id,c.id,c.name,c.damage,c.hp,c.cost,c.type_cost,c.rarity,
    a.id,a.name,a.description
FROM card_instances ci
         JOIN cards c ON c.id=ci.card_id
         LEFT JOIN card_abilities ca ON ca.card_id=c.id
         LEFT JOIN abilities a ON a.id=ca.ability_id
WHERE ci.user_id=p_user_id
ORDER BY ci.id,a.id;
END;
$$;

-- 8.
CREATE OR REPLACE FUNCTION fn_game_get_active(p_user_id INTEGER)
RETURNS TABLE(
    game_id INTEGER,
    player_id INTEGER,
    opponent_user_id INTEGER,
    opponent_nickname VARCHAR(16),
    current_stage INTEGER,
    end_of_stage TIMESTAMPTZ,
    scales_position INTEGER
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE id=p_user_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

RETURN QUERY
SELECT
    g.id,
    CASE WHEN ap.user_id=p_user_id THEN ap.id ELSE dp.id END,
    CASE WHEN ap.user_id=p_user_id THEN dp.user_id ELSE ap.user_id END,
    CASE WHEN ap.user_id=p_user_id THEN du.nickname ELSE au.nickname END,
    g.current_stage,g.end_of_stage,g.scales_position
FROM games g
         JOIN players ap ON ap.id=g.attack_id
         JOIN players dp ON dp.id=g.defense_id
         JOIN users au ON au.id=ap.user_id
         JOIN users du ON du.id=dp.user_id
WHERE p_user_id IN (ap.user_id,dp.user_id)
ORDER BY g.id DESC;
END;
$$;

-- 9.
CREATE OR REPLACE FUNCTION fn_leaderboard_get_page(
    p_page INTEGER,
    p_page_size INTEGER
)
RETURNS TABLE(
    rank_no BIGINT,
    user_id INTEGER,
    nickname VARCHAR(16),
    rating INTEGER,
    max_rating INTEGER,
    total BIGINT
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_page<1 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_PAGE';
END IF;
    IF p_page_size<1 OR p_page_size>100 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_PAGE_SIZE';
END IF;

RETURN QUERY
    WITH ranked AS (
        SELECT
            ROW_NUMBER() OVER(ORDER BY u.rating DESC,u.id) rn,
            u.id,u.nickname,u.rating,u.max_rating,
            COUNT(*) OVER() total_count
        FROM users u
    )
    SELECT r.rn,r.id,r.nickname,r.rating,r.max_rating,r.total_count
    FROM ranked r
    ORDER BY r.rn
OFFSET (p_page-1)*p_page_size
    LIMIT p_page_size;
END;
$$;
