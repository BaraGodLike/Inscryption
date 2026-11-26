-- 28.
-- ADD: returns 3 persisted candidate cards.
-- DELETE: returns all owned CardInstances; NULL selected_id later means
-- "remove nothing".
-- No available reward => zero rows.
CREATE OR REPLACE FUNCTION sp_reward_get_next(p_user_id INTEGER)
RETURNS TABLE(
    award_id INTEGER,
    award_rating INTEGER,
    award_kind award_type,
    option_card_id INTEGER,
    option_card_instance_id INTEGER,
    card_name VARCHAR(32),
    damage INTEGER,
    hp SMALLINT,
    cost SMALLINT,
    type_cost card_cost_type,
    rarity SMALLINT
)
LANGUAGE plpgsql
AS $$
DECLARE
v_user users%ROWTYPE;
    v_award awards%ROWTYPE;
    v_card_id INTEGER;
    v_excluded INTEGER[]:=ARRAY[]::INTEGER[];
    i INTEGER;
BEGIN
SELECT * INTO v_user
FROM users
WHERE id=p_user_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

SELECT a.* INTO v_award
FROM awards a
WHERE a.rating<=v_user.max_rating
  AND (v_user.last_award_id IS NULL OR a.id>v_user.last_award_id)
ORDER BY a.id
    LIMIT 1;

IF NOT FOUND THEN
        RETURN;
END IF;

    IF v_award.type='ADD' THEN
        IF NOT EXISTS(
            SELECT 1 FROM players_awards_cards pac0
            WHERE pac0.user_id=p_user_id AND pac0.award_id=v_award.id
        ) THEN
            FOR i IN 1..3 LOOP
                v_card_id:=fn_random_collectible_card(v_excluded);

                IF v_card_id IS NULL THEN
                    RAISE EXCEPTION USING ERRCODE='P0001',
                        MESSAGE='AWARD_OPTIONS_UNAVAILABLE';
END IF;

INSERT INTO players_awards_cards(award_id,user_id,card_id)
VALUES(v_award.id,p_user_id,v_card_id);

v_excluded:=array_append(v_excluded,v_card_id);
END LOOP;
END IF;

RETURN QUERY
SELECT
    v_award.id,v_award.rating,v_award.type,
    c.id,NULL::INTEGER,
    c.name,c.damage,c.hp,c.cost,c.type_cost,c.rarity
FROM players_awards_cards pac
         JOIN cards c ON c.id=pac.card_id
WHERE pac.user_id=p_user_id
    AND pac.award_id=v_award.id
ORDER BY c.id;
ELSE
        RETURN QUERY
SELECT
    v_award.id,v_award.rating,v_award.type,
    c.id,ci.id,
    c.name,c.damage,c.hp,c.cost,c.type_cost,c.rarity
FROM card_instances ci
         JOIN cards c ON c.id=ci.card_id
WHERE ci.user_id=p_user_id
ORDER BY ci.id;
END IF;
END;
$$;

-- 29.
-- For ADD, p_selected_id = cards.id from the persisted candidates.
-- For DELETE, p_selected_id = card_instances.id, or NULL to delete nothing.
CREATE OR REPLACE FUNCTION sp_reward_claim(
    p_user_id INTEGER,
    p_award_id INTEGER,
    p_selected_id INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
v_user users%ROWTYPE;
    v_award awards%ROWTYPE;
    v_expected_award_id INTEGER;
    v_created_card_instance_id INTEGER;
    v_card_count INTEGER;
BEGIN
SELECT * INTO v_user
FROM users
WHERE id=p_user_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='USER_NOT_FOUND';
END IF;

SELECT a.id INTO v_expected_award_id
FROM awards a
WHERE a.rating<=v_user.max_rating
  AND (v_user.last_award_id IS NULL OR a.id>v_user.last_award_id)
ORDER BY a.id
    LIMIT 1;

IF v_expected_award_id IS NULL OR v_expected_award_id<>p_award_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='AWARD_NOT_AVAILABLE';
END IF;

SELECT * INTO v_award
FROM awards
WHERE id=p_award_id;

IF v_award.type='ADD' THEN
        IF p_selected_id IS NULL OR NOT EXISTS(
            SELECT 1 FROM players_awards_cards
            WHERE user_id=p_user_id
              AND award_id=p_award_id
              AND card_id=p_selected_id
        ) THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_AWARD_OPTION';
END IF;

INSERT INTO card_instances(card_id,user_id)
VALUES(p_selected_id,p_user_id)
    RETURNING id INTO v_created_card_instance_id;
ELSE
        IF p_selected_id IS NOT NULL THEN
            IF NOT EXISTS(
                SELECT 1 FROM card_instances
                WHERE id=p_selected_id AND user_id=p_user_id
            ) THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='CARD_NOT_OWNED';
END IF;

SELECT COUNT(*) INTO v_card_count
FROM card_instances
WHERE user_id=p_user_id;

IF v_card_count<=4 THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='MIN_CARD_COUNT';
END IF;

            -- Game copies stay valid because hand/deck/board store card_id
            -- independently; source_card_instance_id is ON DELETE SET NULL.
DELETE FROM card_instances
WHERE id=p_selected_id AND user_id=p_user_id;
END IF;
END IF;

UPDATE users
SET last_award_id=p_award_id
WHERE id=p_user_id;

DELETE FROM players_awards_cards
WHERE user_id=p_user_id AND award_id=p_award_id;

RETURN v_created_card_instance_id;
END;
$$;
