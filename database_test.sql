\set ON_ERROR_STOP on

-- Integration test data for the PostgreSQL functions.
-- The database was verified empty before this script was run.

-- Remove only this script's fixtures when rerunning it.
DELETE FROM users WHERE nickname IN ('alice', 'bob');
DELETE FROM starter_deck;
DELETE FROM cubs;
DELETE FROM card_abilities;
DELETE FROM cards WHERE name IN (
    'Squirrel', 'Bee', 'Training Dummy', 'Stoat', 'Wolf', 'Mantis',
    'Skeleton', 'Gravedigger', 'Adder'
);
DELETE FROM awards WHERE rating = 0;
DELETE FROM abilities WHERE name IN ('Worthy Sacrifice', 'Bone King', 'Unkillable');

INSERT INTO abilities(name, description)
VALUES
    ('Worthy Sacrifice', 'Counts as three blood when sacrificed.'),
    ('Bone King', 'Grants four bones when sacrificed.'),
    ('Unkillable', 'Returns to the hand after being sacrificed.');

INSERT INTO cards(name, damage, hp, cost, type_cost, is_collectible, rarity)
VALUES
    ('Squirrel', 0, 1, 0, 'NOTHING', FALSE, 0),
    ('Bee', 1, 1, 0, 'NOTHING', FALSE, 0),
    ('Training Dummy', 0, 2, 0, 'NOTHING', TRUE, 0),
    ('Stoat', 1, 2, 1, 'BLOOD', TRUE, 0),
    ('Wolf', 3, 2, 2, 'BLOOD', TRUE, 1),
    ('Mantis', 1, 1, 1, 'BLOOD', TRUE, 0),
    ('Skeleton', 1, 1, 1, 'BONES', TRUE, 0),
    ('Gravedigger', 0, 2, 1, 'BONES', TRUE, 1),
    ('Adder', 1, 1, 2, 'BLOOD', TRUE, 2);

INSERT INTO card_abilities(card_id, ability_id)
SELECT c.id, a.id
FROM cards c
JOIN abilities a ON a.name = 'Unkillable'
WHERE c.name = 'Stoat';

INSERT INTO card_abilities(card_id, ability_id)
SELECT c.id, a.id
FROM cards c
JOIN abilities a ON a.name = 'Worthy Sacrifice'
WHERE c.name = 'Mantis';

INSERT INTO card_abilities(card_id, ability_id)
SELECT c.id, a.id
FROM cards c
JOIN abilities a ON a.name = 'Bone King'
WHERE c.name = 'Gravedigger';

INSERT INTO cubs(cub_id, parent_id)
SELECT cub.id, parent.id
FROM cards cub
JOIN cards parent ON parent.name = 'Stoat'
WHERE cub.name = 'Wolf';

INSERT INTO starter_deck(position, card_id)
SELECT slots.position, c.id
FROM (VALUES
    (1, 'Training Dummy'),
    (2, 'Training Dummy'),
    (3, 'Training Dummy'),
    (4, 'Training Dummy'),
    (5, 'Training Dummy'),
    (6, 'Training Dummy')
) AS slots(position, card_name)
JOIN cards c ON c.name = slots.card_name;

INSERT INTO awards(rating, type)
VALUES (0, 'ADD'), (0, 'DELETE');

DO $$
DECLARE
    alice_id INTEGER;
    bob_id INTEGER;
    game_id INTEGER;
    attack_player_id INTEGER;
    defense_player_id INTEGER;
    hand_id INTEGER;
    board_id INTEGER;
    card_id INTEGER;
    award_id INTEGER;
    selected_card_instance_id INTEGER;
    result_int INTEGER;
    result_bool BOOLEAN;
    result_time TIMESTAMPTZ;
    result_user_id INTEGER;
    result_stage INTEGER;
    result_count INTEGER;
    result_text TEXT;
BEGIN
    -- Authentication and user/card functions.
    SELECT sp_auth_register(
        'alice', 'alice-password', decode(repeat('11', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day'
    ) INTO alice_id;
    SELECT sp_auth_register(
        'bob', 'bob-password', decode(repeat('22', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day'
    ) INTO bob_id;

    IF alice_id IS NULL OR bob_id IS NULL THEN
        RAISE EXCEPTION 'auth register returned NULL';
    END IF;

    PERFORM * FROM fn_auth_get_credentials('alice');
    PERFORM * FROM fn_user_get_profile(alice_id);
    PERFORM * FROM fn_user_get_cards(alice_id);
    PERFORM * FROM fn_leaderboard_get_page(1, 10);
    PERFORM sp_auth_create_refresh_session(
        alice_id, decode(repeat('33', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day'
    );
    SELECT sp_auth_rotate_refresh_token(
        decode(repeat('33', 32), 'hex'), decode(repeat('44', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day'
    ) INTO result_user_id;
    IF result_user_id <> alice_id THEN
        RAISE EXCEPTION 'refresh token rotation returned wrong user';
    END IF;
    PERFORM sp_auth_revoke_refresh_token(decode(repeat('44', 32), 'hex'));

    SELECT id INTO card_id FROM cards WHERE name = 'Stoat';
    SELECT fn_card_has_ability(card_id, 'Unkillable') INTO result_bool;
    IF NOT result_bool THEN
        RAISE EXCEPTION 'fn_card_has_ability failed';
    END IF;
    IF fn_random_collectible_card(ARRAY[]::INTEGER[]) IS NULL THEN
        RAISE EXCEPTION 'fn_random_collectible_card returned NULL';
    END IF;
    IF fn_stage_deadline(2, 60, 60) IS NULL THEN
        RAISE EXCEPTION 'fn_stage_deadline returned NULL';
    END IF;

    -- Lobby lifecycle.
    PERFORM sp_lobby_create(alice_id, FALSE, 60, 60);
    PERFORM * FROM fn_lobby_get_public();
    PERFORM sp_lobby_update_settings(alice_id, alice_id, TRUE, 30, 45);
    PERFORM sp_lobby_join(alice_id, bob_id);
    PERFORM sp_lobby_set_ready(alice_id, alice_id, TRUE);
    PERFORM sp_lobby_set_ready(alice_id, bob_id, TRUE);

    SELECT g.game_id, g.attack_player_id, g.defense_player_id
    INTO game_id, attack_player_id, defense_player_id
    FROM sp_game_start_from_lobby(alice_id, alice_id) AS g;

    IF game_id IS NULL THEN
        RAISE EXCEPTION 'game start returned NULL';
    END IF;
    IF NOT fn_game_contains_player(game_id, attack_player_id) THEN
        RAISE EXCEPTION 'fn_game_contains_player failed';
    END IF;
    IF fn_game_contains_player(game_id, 999999) THEN
        RAISE EXCEPTION 'fn_game_contains_player false-positive';
    END IF;

    PERFORM * FROM fn_game_get_active(alice_id);
    PERFORM * FROM fn_game_get_state(game_id);
    PERFORM sp_game_set_stage_paused(game_id, TRUE);
    SELECT sp_game_set_stage_paused(game_id, FALSE) INTO result_time;
    IF result_time IS NULL THEN
        RAISE EXCEPTION 'unpausing game did not set deadline';
    END IF;

    -- Stage 2: both players play a zero-cost card.
    SELECT h.id INTO hand_id
    FROM hand_cards h
    JOIN players p ON p.id = h.player_id
    JOIN cards c ON c.id = h.card_id
    WHERE p.user_id = alice_id AND c.name = 'Training Dummy'
    LIMIT 1;
    PERFORM * FROM sp_game_play_card(game_id, alice_id, hand_id, 0, NULL);
    PERFORM * FROM sp_game_finish_play_stage(game_id, alice_id);

    SELECT h.id INTO hand_id
    FROM hand_cards h
    JOIN players p ON p.id = h.player_id
    JOIN cards c ON c.id = h.card_id
    WHERE p.user_id = bob_id AND c.name = 'Training Dummy'
    LIMIT 1;
    PERFORM * FROM sp_game_play_card(game_id, bob_id, hand_id, 1, NULL);
    PERFORM * FROM sp_game_finish_play_stage(game_id, bob_id);

    SELECT id INTO board_id FROM board_cards ORDER BY id LIMIT 1;
    SELECT sp_game_apply_move_result(
        game_id,
        jsonb_build_array(jsonb_build_object('id', board_id, 'row', 0, 'column', 2, 'damage', 1, 'hp', 2, 'abilityState', 0))
    ) INTO result_stage;
    IF result_stage <> 5 THEN
        RAISE EXCEPTION 'move result did not advance to stage 5';
    END IF;

    PERFORM * FROM sp_game_apply_attack_result(game_id, 5, '[]'::jsonb, 0);
    PERFORM * FROM sp_game_apply_attack_result(game_id, 6, '[]'::jsonb, 0);

    -- Draw functions in stages 0 and 1.
    -- Roles swap after stage 6: Bob is the attacker for stage 0.
    PERFORM * FROM sp_game_draw_card(game_id, bob_id, 'MAIN');
    PERFORM * FROM sp_game_draw_card(game_id, alice_id, 'SQUIRREL');

    -- Timeout resolver, expired-stage listing, and state read after another cycle.
    UPDATE games SET end_of_stage = CURRENT_TIMESTAMP - interval '1 second' WHERE id = game_id;
    PERFORM * FROM fn_game_get_expired_stages(10);
    PERFORM * FROM sp_game_auto_resolve_stage(game_id);
    PERFORM * FROM sp_game_auto_resolve_stage(game_id);
    PERFORM * FROM fn_game_get_state(game_id);

    -- Rewards: claim an ADD card and then a DELETE reward.
    SELECT r.award_id INTO award_id FROM sp_reward_get_next(alice_id) AS r LIMIT 1;
    SELECT r.option_card_id INTO card_id
    FROM sp_reward_get_next(alice_id) AS r
    WHERE r.option_card_id IS NOT NULL
    LIMIT 1;
    SELECT sp_reward_claim(alice_id, award_id, card_id) INTO selected_card_instance_id;
    IF selected_card_instance_id IS NULL THEN
        RAISE EXCEPTION 'ADD reward did not create a card instance';
    END IF;

    SELECT r.award_id, r.option_card_instance_id
    INTO award_id, selected_card_instance_id
    FROM sp_reward_get_next(alice_id) AS r
    WHERE r.option_card_instance_id IS NOT NULL
    LIMIT 1;
    PERFORM sp_reward_claim(alice_id, award_id, selected_card_instance_id);

    -- End the active game and verify no active game remains.
    SELECT winner_user_id INTO result_user_id
    FROM sp_game_surrender(game_id, bob_id);
    IF result_user_id <> alice_id THEN
        RAISE EXCEPTION 'surrender returned wrong winner';
    END IF;

    IF EXISTS (SELECT 1 FROM fn_game_get_active(alice_id)) THEN
        RAISE EXCEPTION 'game remained active after surrender';
    END IF;

    RAISE NOTICE 'All migration function integration tests passed. alice_id=%, bob_id=%', alice_id, bob_id;
END;
$$;
