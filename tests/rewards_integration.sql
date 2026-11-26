\set ON_ERROR_STOP on
-- Run on a development database seeded by tables.sql. All fixtures roll back.
BEGIN;
DO $$
DECLARE
    owner_id INTEGER;
    opponent_id INTEGER;
    add_id INTEGER;
    delete_id INTEGER;
    add_rating INTEGER;
    delete_rating INTEGER;
    offers INTEGER[];
    copy_id INTEGER;
    hand_id INTEGER;
    attacking_player INTEGER;
BEGIN
    owner_id := sp_auth_register('__reward_owner', 'test', decode(repeat('51', 32), 'hex'), now() + interval '1 day');
    opponent_id := sp_auth_register('__reward_guest', 'test', decode(repeat('52', 32), 'hex'), now() + interval '1 day');
    SELECT id, rating INTO STRICT add_id, add_rating FROM awards ORDER BY id LIMIT 1;
    SELECT id, rating INTO STRICT delete_id, delete_rating FROM awards ORDER BY id LIMIT 1 OFFSET 1;

    UPDATE awards SET rating = 0 WHERE id = delete_id;
    IF EXISTS (SELECT 1 FROM sp_reward_get_next(owner_id)) THEN
        RAISE EXCEPTION 'A later reward bypassed the first locked reward';
    END IF;
    UPDATE awards SET rating = delete_rating WHERE id = delete_id;
    UPDATE users SET max_rating = GREATEST(add_rating, delete_rating) WHERE id IN (owner_id, opponent_id);

    SELECT array_agg(DISTINCT option_card_id ORDER BY option_card_id) INTO offers FROM sp_reward_get_next(owner_id);
    IF cardinality(offers) IS DISTINCT FROM 3
       OR offers IS DISTINCT FROM (SELECT array_agg(option_card_id ORDER BY option_card_id) FROM sp_reward_get_next(owner_id)) THEN
        RAISE EXCEPTION 'The ADD offer did not persist three distinct options';
    END IF;
    IF EXISTS (SELECT 1 FROM cards WHERE id = ANY(offers) AND (NOT is_collectible OR NOT in_reward_pool)) THEN
        RAISE EXCEPTION 'ADD selected a card outside the reward pool';
    END IF;
    BEGIN
        PERFORM sp_reward_claim(owner_id, delete_id, NULL);
        RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'An out-of-order reward claim succeeded';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'AWARD_NOT_AVAILABLE' THEN RAISE; END IF;
    END;
    PERFORM sp_reward_claim(owner_id, add_id, offers[1]);
    IF (SELECT count(*) FROM card_instances WHERE user_id = owner_id) <> 7
       OR EXISTS (SELECT 1 FROM players_awards_cards WHERE user_id = owner_id AND award_id = add_id) THEN
        RAISE EXCEPTION 'ADD did not add one owned card and clear its candidates';
    END IF;

    BEGIN
        PERFORM sp_reward_claim(owner_id, delete_id, (SELECT min(id) FROM card_instances WHERE user_id = opponent_id));
        RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'Deleting another user''s card succeeded';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'CARD_NOT_OWNED' THEN RAISE; END IF;
    END;

    PERFORM sp_lobby_create_public_safe(owner_id, NULL, NULL);
    PERFORM sp_lobby_join_public_safe(owner_id, opponent_id);
    PERFORM * FROM sp_lobby_set_ready(owner_id, owner_id, TRUE);
    PERFORM * FROM sp_lobby_set_ready(owner_id, opponent_id, TRUE);
    SELECT attack_player_id INTO attacking_player FROM sp_game_start_from_lobby(owner_id, owner_id);
    SELECT id, source_card_instance_id INTO hand_id, copy_id FROM hand_cards WHERE player_id = attacking_player ORDER BY id LIMIT 1;
    PERFORM sp_reward_claim(owner_id, delete_id, copy_id);
    IF EXISTS (SELECT 1 FROM card_instances WHERE id = copy_id)
       OR NOT EXISTS (SELECT 1 FROM hand_cards WHERE id = hand_id AND source_card_instance_id IS NULL) THEN
        RAISE EXCEPTION 'Deleting an instance damaged its existing game copy';
    END IF;

    UPDATE users SET last_award_id = add_id WHERE id = opponent_id;
    DELETE FROM card_instances WHERE id IN (SELECT id FROM card_instances WHERE user_id = opponent_id ORDER BY id LIMIT 2);
    BEGIN
        PERFORM sp_reward_claim(opponent_id, delete_id, (SELECT min(id) FROM card_instances WHERE user_id = opponent_id));
        RAISE EXCEPTION USING ERRCODE = 'P0002', MESSAGE = 'DELETE removed a card below the four-card minimum';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'MIN_CARD_COUNT' THEN RAISE; END IF;
    END;
    PERFORM sp_reward_claim(opponent_id, delete_id, NULL);
    IF (SELECT count(*) FROM card_instances WHERE user_id = opponent_id) <> 4
       OR (SELECT last_award_id FROM users WHERE id = opponent_id) <> delete_id THEN
        RAISE EXCEPTION 'Skipping removal changed the collection or did not claim the reward';
    END IF;
END;
$$;
ROLLBACK;
