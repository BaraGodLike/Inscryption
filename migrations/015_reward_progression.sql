-- Find the first unclaimed reward before checking its rating threshold.
CREATE OR REPLACE FUNCTION fn_reward_available(p_user_id INTEGER)
RETURNS awards LANGUAGE sql STABLE AS $$
    SELECT next_award.*
    FROM users u
    CROSS JOIN LATERAL (
        SELECT a.* FROM awards a
        WHERE u.last_award_id IS NULL OR a.id > u.last_award_id
        ORDER BY a.id
        LIMIT 1
    ) next_award
    WHERE u.id = p_user_id AND next_award.rating <= u.max_rating;
$$;

CREATE OR REPLACE FUNCTION sp_reward_get_next(p_user_id INTEGER)
RETURNS TABLE(
    award_id INTEGER, award_rating INTEGER, award_kind award_type, option_card_id INTEGER,
    option_card_instance_id INTEGER, card_name VARCHAR(32), damage INTEGER, hp SMALLINT,
    cost SMALLINT, type_cost card_cost_type, rarity SMALLINT
)
LANGUAGE plpgsql AS $$
DECLARE
    v_award awards%ROWTYPE;
    v_card_id INTEGER;
    v_excluded INTEGER[];
BEGIN
    PERFORM id FROM users WHERE id = p_user_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'USER_NOT_FOUND';
    END IF;

    v_award := fn_reward_available(p_user_id);
    IF v_award.id IS NULL THEN RETURN; END IF;

    IF v_award.type = 'ADD' THEN
        IF NOT EXISTS (
            SELECT 1 FROM players_awards_cards p WHERE p.user_id = p_user_id AND p.award_id = v_award.id
        ) THEN
            v_excluded := ARRAY(SELECT id FROM cards WHERE is_collectible AND NOT in_reward_pool);
            FOR i IN 1..3 LOOP
                v_card_id := fn_random_collectible_card(v_excluded);
                IF v_card_id IS NULL THEN
                    RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'AWARD_OPTIONS_UNAVAILABLE';
                END IF;
                INSERT INTO players_awards_cards (award_id, user_id, card_id)
                VALUES (v_award.id, p_user_id, v_card_id);
                v_excluded := array_append(v_excluded, v_card_id);
            END LOOP;
        END IF;

        RETURN QUERY
        SELECT v_award.id, v_award.rating, v_award.type, c.id, NULL::INTEGER,
            c.name, c.damage, c.hp, c.cost, c.type_cost, c.rarity
        FROM players_awards_cards p JOIN cards c ON c.id = p.card_id
        WHERE p.user_id = p_user_id AND p.award_id = v_award.id
        ORDER BY c.id;
    ELSE
        -- A DELETE reward remains skippable even with an empty collection.
        RETURN QUERY
        SELECT v_award.id, v_award.rating, v_award.type, c.id, ci.id,
            c.name, c.damage, c.hp, c.cost, c.type_cost, c.rarity
        FROM users u
        LEFT JOIN card_instances ci ON ci.user_id = u.id
        LEFT JOIN cards c ON c.id = ci.card_id
        WHERE u.id = p_user_id
        ORDER BY ci.id;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION sp_reward_claim(p_user_id INTEGER, p_award_id INTEGER, p_selected_id INTEGER)
RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE
    v_award awards%ROWTYPE;
    v_created_id INTEGER;
BEGIN
    PERFORM id FROM users WHERE id = p_user_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'USER_NOT_FOUND';
    END IF;

    v_award := fn_reward_available(p_user_id);
    IF v_award.id IS NULL OR v_award.id IS DISTINCT FROM p_award_id THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'AWARD_NOT_AVAILABLE';
    END IF;

    IF v_award.type = 'ADD' THEN
        IF NOT EXISTS (
            SELECT 1 FROM players_awards_cards
            WHERE user_id = p_user_id AND award_id = p_award_id AND card_id = p_selected_id
        ) THEN
            RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'INVALID_AWARD_OPTION';
        END IF;
        INSERT INTO card_instances (card_id, user_id) VALUES (p_selected_id, p_user_id)
        RETURNING id INTO v_created_id;
    ELSIF p_selected_id IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM card_instances WHERE id = p_selected_id AND user_id = p_user_id) THEN
            RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'CARD_NOT_OWNED';
        END IF;
        IF (SELECT count(*) FROM card_instances WHERE user_id = p_user_id) <= 4 THEN
            RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'MIN_CARD_COUNT';
        END IF;
        DELETE FROM card_instances WHERE id = p_selected_id AND user_id = p_user_id;
    END IF;

    UPDATE users SET last_award_id = p_award_id WHERE id = p_user_id;
    DELETE FROM players_awards_cards WHERE user_id = p_user_id AND award_id = p_award_id;
    RETURN v_created_id;
END;
$$;
