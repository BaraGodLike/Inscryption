\set ON_ERROR_STOP on
-- Run against a disposable database after tables.sql.
-- All test data is rolled back.
BEGIN;
DO $$
DECLARE
    first_user INTEGER; second_user INTEGER; game INTEGER; attacker INTEGER;
    free_hand INTEGER; blood_hand INTEGER; sacrifice INTEGER; old_hand_count INTEGER;
    got_expected BOOLEAN;
BEGIN
    first_user := sp_auth_register('__test_play_a', 'test', decode(repeat('11', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day');
    second_user := sp_auth_register('__test_play_b', 'test', decode(repeat('22', 32), 'hex'), CURRENT_TIMESTAMP + interval '1 day');
    PERFORM * FROM sp_lobby_create_public_safe(first_user, NULL, NULL);
    PERFORM sp_lobby_join_public_safe(first_user, second_user);
    PERFORM * FROM sp_lobby_set_ready(first_user, first_user, TRUE);
    PERFORM * FROM sp_lobby_set_ready(first_user, second_user, TRUE);
    SELECT game_id, attack_player_id INTO game, attacker FROM sp_game_start_from_lobby(first_user, first_user);
    INSERT INTO hand_cards(player_id,card_id) SELECT attacker,id FROM cards WHERE name='Ash Pika' RETURNING id INTO free_hand;
    INSERT INTO hand_cards(player_id,card_id) SELECT attacker,id FROM cards WHERE name='Bramble Marten' RETURNING id INTO blood_hand;

    PERFORM sp_game_play_card_timed(game, first_user, free_hand, 0, ARRAY[]::INTEGER[]);
    SELECT id INTO sacrifice FROM board_cards WHERE player_id=attacker AND row_no=0 AND column_no=0;
    SELECT count(*) INTO old_hand_count FROM hand_cards WHERE player_id=attacker;
    got_expected := FALSE;
    BEGIN
        PERFORM sp_game_play_card_timed(game, first_user, blood_hand, 1, ARRAY[sacrifice, sacrifice]);
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'EXTRA_SACRIFICE' THEN RAISE; END IF;
        got_expected := TRUE;
    END;
    IF NOT got_expected OR NOT EXISTS (SELECT 1 FROM board_cards WHERE id=sacrifice)
       OR (SELECT count(*) FROM hand_cards WHERE player_id=attacker) <> old_hand_count
       OR (SELECT bones FROM players WHERE id=attacker) <> 0 THEN
        RAISE EXCEPTION 'Invalid sacrifices did not roll back';
    END IF;
    PERFORM sp_game_play_card_timed(game, first_user, blood_hand, 1, ARRAY[sacrifice]);
    IF EXISTS (SELECT 1 FROM board_cards WHERE id=sacrifice)
       OR (SELECT bones FROM players WHERE id=attacker) <> 1
       OR NOT EXISTS (SELECT 1 FROM board_cards WHERE player_id=attacker AND row_no=0 AND column_no=1) THEN
        RAISE EXCEPTION 'Valid sacrifice or card placement failed';
    END IF;
    UPDATE games SET end_of_stage=clock_timestamp() - interval '1 second' WHERE id=game;
    got_expected := FALSE;
    BEGIN
        PERFORM sp_game_play_card_timed(game, first_user, blood_hand, 2, ARRAY[]::INTEGER[]);
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
        IF SQLERRM <> 'STAGE_EXPIRED' THEN RAISE; END IF;
        got_expected := TRUE;
    END;
    IF NOT got_expected THEN RAISE EXCEPTION 'Expired stage accepted an action'; END IF;
END;
$$;
ROLLBACK;
