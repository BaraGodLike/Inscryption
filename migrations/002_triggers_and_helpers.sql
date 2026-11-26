-- A permanent CardInstance may only point at a collectible card.
CREATE OR REPLACE FUNCTION trg_card_instance_collectible()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM cards
        WHERE id = NEW.card_id AND is_collectible
    ) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='CARD_NOT_COLLECTIBLE';
END IF;
RETURN NEW;
END;
$$;

CREATE TRIGGER card_instances_collectible_check
    BEFORE INSERT OR UPDATE OF card_id ON card_instances
    FOR EACH ROW EXECUTE FUNCTION trg_card_instance_collectible();

CREATE OR REPLACE FUNCTION fn_stage_deadline(
    p_stage INTEGER,
    p_max_time_take INTEGER,
    p_max_time_set INTEGER
)
RETURNS TIMESTAMPTZ
LANGUAGE sql
VOLATILE
AS $$
SELECT CASE
           WHEN p_stage IN (0,1) AND p_max_time_take IS NOT NULL
               THEN CURRENT_TIMESTAMP + make_interval(secs => p_max_time_take)
           WHEN p_stage IN (2,3) AND p_max_time_set IS NOT NULL
               THEN CURRENT_TIMESTAMP + make_interval(secs => p_max_time_set)
           ELSE NULL
           END;
$$;

CREATE OR REPLACE FUNCTION fn_game_contains_player(
    p_game_id INTEGER,
    p_player_id INTEGER
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
SELECT EXISTS(
    SELECT 1 FROM games
    WHERE id = p_game_id
      AND p_player_id IN (attack_id, defense_id)
);
$$;

CREATE OR REPLACE FUNCTION fn_card_has_ability(
    p_card_id INTEGER,
    p_ability_name VARCHAR
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
SELECT EXISTS(
    SELECT 1
    FROM card_abilities ca
             JOIN abilities a ON a.id = ca.ability_id
    WHERE ca.card_id = p_card_id
      AND a.name = p_ability_name
);
$$;

CREATE OR REPLACE FUNCTION fn_random_collectible_card(
    p_excluded_card_ids INTEGER[] DEFAULT ARRAY[]::INTEGER[]
)
RETURNS INTEGER
LANGUAGE plpgsql
VOLATILE
AS $$
DECLARE
v_total INTEGER;
    v_roll DOUBLE PRECISION;
    v_rarity SMALLINT;
    v_card_id INTEGER;
BEGIN
WITH available AS (
    SELECT rw.rarity, rw.weight
    FROM card_rarity_weights rw
    WHERE EXISTS (
        SELECT 1 FROM cards c
        WHERE c.rarity = rw.rarity
          AND c.is_collectible
          AND NOT (c.id = ANY(COALESCE(p_excluded_card_ids, ARRAY[]::INTEGER[])))
    )
)
SELECT COALESCE(SUM(weight),0) INTO v_total FROM available;

IF v_total = 0 THEN
        RETURN NULL;
END IF;

    v_roll := random() * v_total;

WITH available AS (
    SELECT
        rw.rarity,
        SUM(rw.weight) OVER (ORDER BY rw.rarity) AS cumulative_weight
    FROM card_rarity_weights rw
    WHERE EXISTS (
        SELECT 1 FROM cards c
        WHERE c.rarity = rw.rarity
          AND c.is_collectible
          AND NOT (c.id = ANY(COALESCE(p_excluded_card_ids, ARRAY[]::INTEGER[])))
    )
)
SELECT rarity INTO v_rarity
FROM available
WHERE v_roll < cumulative_weight
ORDER BY rarity
    LIMIT 1;

SELECT id INTO v_card_id
FROM cards
WHERE is_collectible
  AND rarity = v_rarity
  AND NOT (id = ANY(COALESCE(p_excluded_card_ids, ARRAY[]::INTEGER[])))
ORDER BY random()
    LIMIT 1;

RETURN v_card_id;
END;
$$;

