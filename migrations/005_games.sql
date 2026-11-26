CREATE OR REPLACE FUNCTION sp_game_start_from_lobby(
    p_host_id INTEGER,
    p_first_attacker_user_id INTEGER
)
RETURNS TABLE(
    game_id INTEGER,
    attack_player_id INTEGER,
    defense_player_id INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
v_lobby lobbies%ROWTYPE;
    v_host_count INTEGER;
    v_guest_count INTEGER;
    v_host_player_id INTEGER;
    v_guest_player_id INTEGER;
    v_attack_player_id INTEGER;
    v_defense_player_id INTEGER;
    v_game_id INTEGER;
BEGIN
SELECT * INTO v_lobby
FROM lobbies
WHERE host_id=p_host_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='LOBBY_NOT_FOUND';
END IF;

    IF v_lobby.guest_id IS NULL
       OR NOT v_lobby.host_ready
       OR NOT v_lobby.guest_ready THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='PLAYERS_NOT_READY';
END IF;

    IF p_first_attacker_user_id NOT IN (v_lobby.host_id,v_lobby.guest_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_ATTACKER';
END IF;

SELECT COUNT(*) INTO v_host_count
FROM card_instances WHERE user_id=v_lobby.host_id;

SELECT COUNT(*) INTO v_guest_count
FROM card_instances WHERE user_id=v_lobby.guest_id;

IF v_host_count<4 OR v_guest_count<4 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NOT_ENOUGH_CARDS';
END IF;

INSERT INTO players(user_id,squirrels,bones)
VALUES(v_lobby.host_id,v_host_count,0)
    RETURNING id INTO v_host_player_id;

INSERT INTO players(user_id,squirrels,bones)
VALUES(v_lobby.guest_id,v_guest_count,0)
    RETURNING id INTO v_guest_player_id;

IF p_first_attacker_user_id=v_lobby.host_id THEN
        v_attack_player_id:=v_host_player_id;
        v_defense_player_id:=v_guest_player_id;
ELSE
        v_attack_player_id:=v_guest_player_id;
        v_defense_player_id:=v_host_player_id;
END IF;

INSERT INTO games(
    attack_id,defense_id,max_time_take,max_time_set,
    current_stage,end_of_stage,scales_position
)
VALUES(
          v_attack_player_id,v_defense_player_id,
          v_lobby.sec_to_take_card,v_lobby.sec_to_set_up_card,
          2,
          fn_stage_deadline(2,v_lobby.sec_to_take_card,v_lobby.sec_to_set_up_card),
          0
      )
    RETURNING id INTO v_game_id;

-- Shuffle each collection once and split it into opening hand + deck.
CREATE TEMP TABLE tmp_start_cards(
        player_id INTEGER,
        source_card_instance_id INTEGER,
        card_id INTEGER,
        rn INTEGER
    ) ON COMMIT DROP;

INSERT INTO tmp_start_cards
SELECT
    v_host_player_id,ci.id,ci.card_id,
    ROW_NUMBER() OVER(ORDER BY random(),ci.id)
FROM card_instances ci
WHERE ci.user_id=v_lobby.host_id;

INSERT INTO tmp_start_cards
SELECT
    v_guest_player_id,ci.id,ci.card_id,
    ROW_NUMBER() OVER(ORDER BY random(),ci.id)
FROM card_instances ci
WHERE ci.user_id=v_lobby.guest_id;

INSERT INTO hand_cards(player_id,card_id,source_card_instance_id)
SELECT player_id,card_id,source_card_instance_id
FROM tmp_start_cards
WHERE rn<=4;

INSERT INTO deck_cards(player_id,card_id,source_card_instance_id,position)
SELECT player_id,card_id,source_card_instance_id,rn-4
FROM tmp_start_cards
WHERE rn>4;

DELETE FROM lobbies WHERE host_id=p_host_id;

RETURN QUERY
SELECT v_game_id,v_attack_player_id,v_defense_player_id;
END;
$$;

-- 18. Dapper-friendly flat game state.
-- entity_type: game, player, hand, deck, board, ability, cub.
CREATE OR REPLACE FUNCTION fn_game_get_state(p_game_id INTEGER)
RETURNS TABLE(
    entity_type TEXT,
    game_id INTEGER,
    attack_player_id INTEGER,
    defense_player_id INTEGER,
    max_time_take INTEGER,
    max_time_set INTEGER,
    current_stage INTEGER,
    end_of_stage TIMESTAMPTZ,
    scales_position INTEGER,

    player_id INTEGER,
    user_id INTEGER,
    nickname VARCHAR(16),
    squirrels INTEGER,
    bones INTEGER,

    entity_id INTEGER,
    card_id INTEGER,
    source_card_instance_id INTEGER,
    "position" INTEGER,
    row_no SMALLINT,
    column_no SMALLINT,
    damage INTEGER,
    hp INTEGER,
    ability_state INTEGER,

    card_name VARCHAR(32),
    base_damage INTEGER,
    base_hp SMALLINT,
    cost SMALLINT,
    type_cost card_cost_type,

    ability_id INTEGER,
    ability_name VARCHAR(32),
    ability_description TEXT,
    cub_card_id INTEGER
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM games WHERE id=p_game_id) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;

RETURN QUERY
SELECT
    'game'::TEXT,
    g.id,g.attack_id,g.defense_id,g.max_time_take,g.max_time_set,
    g.current_stage,g.end_of_stage,g.scales_position,
    NULL::INTEGER,NULL::INTEGER,NULL::VARCHAR(16),
    NULL::INTEGER,NULL::INTEGER,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    NULL::INTEGER,NULL::SMALLINT,NULL::SMALLINT,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    NULL::VARCHAR(32),NULL::INTEGER,NULL::SMALLINT,
    NULL::SMALLINT,NULL::card_cost_type,
    NULL::INTEGER,NULL::VARCHAR(32),NULL::TEXT,NULL::INTEGER
FROM games g
WHERE g.id=p_game_id;

RETURN QUERY
SELECT
    'player'::TEXT,
    g.id,g.attack_id,g.defense_id,g.max_time_take,g.max_time_set,
    g.current_stage,g.end_of_stage,g.scales_position,
    p.id,p.user_id,u.nickname,p.squirrels,p.bones,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    NULL::INTEGER,NULL::SMALLINT,NULL::SMALLINT,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    NULL::VARCHAR(32),NULL::INTEGER,NULL::SMALLINT,
    NULL::SMALLINT,NULL::card_cost_type,
    NULL::INTEGER,NULL::VARCHAR(32),NULL::TEXT,NULL::INTEGER
FROM games g
         JOIN players p ON p.id IN (g.attack_id,g.defense_id)
         JOIN users u ON u.id=p.user_id
WHERE g.id=p_game_id
ORDER BY p.id;

RETURN QUERY
SELECT
    'hand'::TEXT,
    g.id,g.attack_id,g.defense_id,g.max_time_take,g.max_time_set,
    g.current_stage,g.end_of_stage,g.scales_position,
    h.player_id,p.user_id,u.nickname,p.squirrels,p.bones,
    h.id,h.card_id,h.source_card_instance_id,
    NULL::INTEGER,NULL::SMALLINT,NULL::SMALLINT,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    c.name,c.damage,c.hp,c.cost,c.type_cost,
    NULL::INTEGER,NULL::VARCHAR(32),NULL::TEXT,NULL::INTEGER
FROM games g
         JOIN players p ON p.id IN (g.attack_id,g.defense_id)
         JOIN users u ON u.id=p.user_id
         JOIN hand_cards h ON h.player_id=p.id
         JOIN cards c ON c.id=h.card_id
WHERE g.id=p_game_id
ORDER BY h.player_id,h.id;

RETURN QUERY
SELECT
    'deck'::TEXT,
    g.id,g.attack_id,g.defense_id,g.max_time_take,g.max_time_set,
    g.current_stage,g.end_of_stage,g.scales_position,
    d.player_id,p.user_id,u.nickname,p.squirrels,p.bones,
    d.id,d.card_id,d.source_card_instance_id,
    d.position,NULL::SMALLINT,NULL::SMALLINT,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    c.name,c.damage,c.hp,c.cost,c.type_cost,
    NULL::INTEGER,NULL::VARCHAR(32),NULL::TEXT,NULL::INTEGER
FROM games g
         JOIN players p ON p.id IN (g.attack_id,g.defense_id)
         JOIN users u ON u.id=p.user_id
         JOIN deck_cards d ON d.player_id=p.id
         JOIN cards c ON c.id=d.card_id
WHERE g.id=p_game_id
ORDER BY d.player_id,d.position;

RETURN QUERY
SELECT
    'board'::TEXT,
    g.id,g.attack_id,g.defense_id,g.max_time_take,g.max_time_set,
    g.current_stage,g.end_of_stage,g.scales_position,
    b.player_id,p.user_id,u.nickname,p.squirrels,p.bones,
    b.id,b.card_id,b.source_card_instance_id,
    NULL::INTEGER,b.row_no,b.column_no,
    b.damage,b.hp,b.ability_state,
    c.name,c.damage,c.hp,c.cost,c.type_cost,
    NULL::INTEGER,NULL::VARCHAR(32),NULL::TEXT,NULL::INTEGER
FROM games g
         JOIN players p ON p.id IN (g.attack_id,g.defense_id)
         JOIN users u ON u.id=p.user_id
         JOIN board_cards b ON b.player_id=p.id
         JOIN cards c ON c.id=b.card_id
WHERE g.id=p_game_id
ORDER BY b.player_id,b.row_no,b.column_no;

RETURN QUERY
    WITH present_cards AS (
        SELECT h.card_id
        FROM hand_cards h
        JOIN games g ON h.player_id IN (g.attack_id,g.defense_id)
        WHERE g.id=p_game_id
        UNION
        SELECT d.card_id
        FROM deck_cards d
        JOIN games g ON d.player_id IN (g.attack_id,g.defense_id)
        WHERE g.id=p_game_id
        UNION
        SELECT b.card_id
        FROM board_cards b
        JOIN games g ON b.player_id IN (g.attack_id,g.defense_id)
        WHERE g.id=p_game_id
    )
SELECT
    'ability'::TEXT,
    p_game_id,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    NULL::INTEGER,NULL::TIMESTAMPTZ,NULL::INTEGER,
    NULL::INTEGER,NULL::INTEGER,NULL::VARCHAR(16),
    NULL::INTEGER,NULL::INTEGER,
    NULL::INTEGER,ca.card_id,NULL::INTEGER,
    NULL::INTEGER,NULL::SMALLINT,NULL::SMALLINT,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    c.name,c.damage,c.hp,c.cost,c.type_cost,
    a.id,a.name,a.description,NULL::INTEGER
FROM present_cards pc
         JOIN cards c ON c.id=pc.card_id
         JOIN card_abilities ca ON ca.card_id=c.id
         JOIN abilities a ON a.id=ca.ability_id
ORDER BY ca.card_id,a.id;

RETURN QUERY
    WITH present_cards AS (
        SELECT h.card_id
        FROM hand_cards h
        JOIN games g ON h.player_id IN (g.attack_id,g.defense_id)
        WHERE g.id=p_game_id
        UNION
        SELECT d.card_id
        FROM deck_cards d
        JOIN games g ON d.player_id IN (g.attack_id,g.defense_id)
        WHERE g.id=p_game_id
        UNION
        SELECT b.card_id
        FROM board_cards b
        JOIN games g ON b.player_id IN (g.attack_id,g.defense_id)
        WHERE g.id=p_game_id
    )
SELECT
    'cub'::TEXT,
    p_game_id,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    NULL::INTEGER,NULL::TIMESTAMPTZ,NULL::INTEGER,
    NULL::INTEGER,NULL::INTEGER,NULL::VARCHAR(16),
    NULL::INTEGER,NULL::INTEGER,
    NULL::INTEGER,cu.parent_id,NULL::INTEGER,
    NULL::INTEGER,NULL::SMALLINT,NULL::SMALLINT,
    NULL::INTEGER,NULL::INTEGER,NULL::INTEGER,
    c.name,c.damage,c.hp,c.cost,c.type_cost,
    NULL::INTEGER,NULL::VARCHAR(32),NULL::TEXT,cu.cub_id
FROM present_cards pc
         JOIN cubs cu ON cu.parent_id=pc.card_id
         JOIN cards c ON c.id=cu.parent_id
ORDER BY cu.parent_id;
END;
$$;

-- 19.
CREATE OR REPLACE FUNCTION sp_game_set_stage_paused(
    p_game_id INTEGER,
    p_paused BOOLEAN
)
RETURNS TIMESTAMPTZ
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_deadline TIMESTAMPTZ;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;

    v_deadline:=CASE
        WHEN p_paused THEN NULL
        ELSE fn_stage_deadline(
            v_game.current_stage,
            v_game.max_time_take,
            v_game.max_time_set
        )
END;

UPDATE games
SET end_of_stage=v_deadline
WHERE id=p_game_id;

RETURN v_deadline;
END;
$$;


-- 20.
CREATE OR REPLACE FUNCTION sp_game_draw_card(
    p_game_id INTEGER,
    p_user_id INTEGER,
    p_deck_type VARCHAR(16)
)
RETURNS TABLE(
    hand_card_id INTEGER,
    card_id INTEGER,
    card_name VARCHAR(32),
    source_card_instance_id INTEGER,
    current_stage INTEGER,
    end_of_stage TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_player_id INTEGER;
    v_player_user_id INTEGER;
    v_deck_card deck_cards%ROWTYPE;
    v_squirrel_card_id INTEGER;
    v_new_hand_id INTEGER;
    v_card_id INTEGER;
    v_source_id INTEGER;
    v_next_stage INTEGER;
    v_deadline TIMESTAMPTZ;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;
    IF v_game.current_stage NOT IN (0,1) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_STAGE';
END IF;

    v_player_id:=CASE
        WHEN v_game.current_stage=0 THEN v_game.attack_id
        ELSE v_game.defense_id
END;

SELECT user_id INTO v_player_user_id
FROM players
WHERE id=v_player_id
    FOR UPDATE;

IF v_player_user_id<>p_user_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NOT_GAME_PLAYER';
END IF;

    IF upper(p_deck_type)='MAIN' THEN
SELECT * INTO v_deck_card
FROM deck_cards
WHERE player_id=v_player_id
ORDER BY position
    LIMIT 1
        FOR UPDATE;

IF NOT FOUND THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='DECK_EMPTY';
END IF;

INSERT INTO hand_cards(player_id,card_id,source_card_instance_id)
VALUES(v_player_id,v_deck_card.card_id,v_deck_card.source_card_instance_id)
    RETURNING id INTO v_new_hand_id;

v_card_id:=v_deck_card.card_id;
        v_source_id:=v_deck_card.source_card_instance_id;

DELETE FROM deck_cards WHERE id=v_deck_card.id;

ELSIF upper(p_deck_type)='SQUIRREL' THEN
        IF (SELECT squirrels FROM players WHERE id=v_player_id)<=0 THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='SQUIRREL_DECK_EMPTY';
END IF;

SELECT id INTO v_squirrel_card_id
FROM cards
WHERE name='Squirrel' AND NOT is_collectible
    LIMIT 1;

IF v_squirrel_card_id IS NULL THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='SQUIRREL_CARD_NOT_CONFIGURED';
END IF;

UPDATE players
SET squirrels=squirrels-1
WHERE id=v_player_id;

INSERT INTO hand_cards(player_id,card_id,source_card_instance_id)
VALUES(v_player_id,v_squirrel_card_id,NULL)
    RETURNING id INTO v_new_hand_id;

v_card_id:=v_squirrel_card_id;
        v_source_id:=NULL;
ELSE
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_DECK_TYPE';
END IF;

    v_next_stage:=CASE WHEN v_game.current_stage=0 THEN 1 ELSE 2 END;
    v_deadline:=fn_stage_deadline(
        v_next_stage,v_game.max_time_take,v_game.max_time_set
    );

UPDATE games
SET current_stage=v_next_stage,
    end_of_stage=v_deadline
WHERE id=p_game_id;

RETURN QUERY
SELECT
    v_new_hand_id,v_card_id,c.name,v_source_id,
    v_next_stage,v_deadline
FROM cards c
WHERE c.id=v_card_id;
END;
$$;

-- 21.
-- p_sacrifice_ids are BoardCards ids in the exact sacrifice order.
-- Fog disables abilities, therefore Worthy Sacrifice / Bone King / Unkillable
-- only work for a sacrificed card in row_no=1.
CREATE OR REPLACE FUNCTION sp_game_play_card(
    p_game_id INTEGER,
    p_user_id INTEGER,
    p_hand_card_id INTEGER,
    p_fog_column INTEGER,
    p_sacrifice_ids INTEGER[]
)
RETURNS TABLE(
    bones INTEGER,
    change_type TEXT,
    changed_card_id INTEGER,
    card_id INTEGER,
    row_no SMALLINT,
    column_no SMALLINT
)
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_player players%ROWTYPE;
    v_hand hand_cards%ROWTYPE;
    v_card cards%ROWTYPE;
    v_sac board_cards%ROWTYPE;
    v_sac_id INTEGER;
    v_sac_count INTEGER:=COALESCE(array_length(p_sacrifice_ids,1),0);
    v_blood INTEGER:=0;
    v_blood_value INTEGER;
    v_bones_gain INTEGER;
    v_returned_hand_id INTEGER;
    v_new_board_id INTEGER;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;
    IF v_game.current_stage NOT IN (2,3) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_STAGE';
END IF;

SELECT p.* INTO v_player
FROM players p
WHERE p.id=CASE
               WHEN v_game.current_stage=2 THEN v_game.attack_id
               ELSE v_game.defense_id
    END
    FOR UPDATE;

IF v_player.user_id<>p_user_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NOT_CURRENT_PLAYER';
END IF;

SELECT * INTO v_hand
FROM hand_cards
WHERE id=p_hand_card_id AND player_id=v_player.id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='CARD_NOT_IN_HAND';
END IF;

    IF p_fog_column NOT BETWEEN 0 AND 3 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_FOG_COLUMN';
END IF;

    IF EXISTS(
        SELECT 1 FROM board_cards b
        WHERE b.player_id=v_player.id
          AND b.row_no=0
          AND b.column_no=p_fog_column
    ) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='FOG_SLOT_OCCUPIED';
END IF;

SELECT * INTO v_card FROM cards WHERE id=v_hand.card_id;

IF v_card.type_cost='BONES' THEN
        IF v_player.bones<v_card.cost THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INSUFFICIENT_BONES';
END IF;
        IF v_sac_count>0 THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='EXTRA_SACRIFICE';
END IF;

UPDATE players
SET bones=bones-v_card.cost
WHERE id=v_player.id;

ELSIF v_card.type_cost='BLOOD' THEN
        IF v_card.cost=0 AND v_sac_count>0 THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='EXTRA_SACRIFICE';
END IF;
        IF v_card.cost>0 AND v_sac_count=0 THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INSUFFICIENT_BLOOD';
END IF;

        FOREACH v_sac_id IN ARRAY COALESCE(p_sacrifice_ids,ARRAY[]::INTEGER[]) LOOP
            IF v_blood>=v_card.cost THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='EXTRA_SACRIFICE';
END IF;

SELECT * INTO v_sac
FROM board_cards
WHERE id=v_sac_id AND player_id=v_player.id
    FOR UPDATE;

IF NOT FOUND THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_SACRIFICE';
END IF;

            v_blood_value:=CASE
                WHEN v_sac.row_no=1
                 AND fn_card_has_ability(v_sac.card_id,'Worthy Sacrifice')
                    THEN 3
                ELSE 1
END;

            v_bones_gain:=CASE
                WHEN v_sac.row_no=1
                 AND fn_card_has_ability(v_sac.card_id,'Bone King')
                    THEN 4
                ELSE 1
END;

            v_blood:=v_blood+v_blood_value;

UPDATE players
SET bones=bones+v_bones_gain
WHERE id=v_player.id;

IF v_sac.row_no=1
               AND fn_card_has_ability(v_sac.card_id,'Unkillable') THEN
                INSERT INTO hand_cards(player_id,card_id,source_card_instance_id)
                VALUES(v_player.id,v_sac.card_id,v_sac.source_card_instance_id)
                RETURNING id INTO v_returned_hand_id;

                bones:=(SELECT p.bones FROM players p WHERE p.id=v_player.id);
                change_type:='RETURNED_TO_HAND';
                changed_card_id:=v_returned_hand_id;
                card_id:=v_sac.card_id;
                row_no:=NULL;
                column_no:=NULL;
                RETURN NEXT;
END IF;

DELETE FROM board_cards WHERE id=v_sac.id;

bones:=(SELECT p.bones FROM players p WHERE p.id=v_player.id);
            change_type:='SACRIFICED';
            changed_card_id:=v_sac.id;
            card_id:=v_sac.card_id;
            row_no:=v_sac.row_no;
            column_no:=v_sac.column_no;
            RETURN NEXT;
END LOOP;

        IF v_blood<v_card.cost THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INSUFFICIENT_BLOOD';
END IF;
ELSE
        IF v_sac_count>0 THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='EXTRA_SACRIFICE';
END IF;
END IF;

DELETE FROM hand_cards WHERE id=v_hand.id;

INSERT INTO board_cards(
    player_id,card_id,source_card_instance_id,
    row_no,column_no,damage,ability_state,hp
)
VALUES(
          v_player.id,v_hand.card_id,v_hand.source_card_instance_id,
          0,p_fog_column,v_card.damage,0,v_card.hp
      )
    RETURNING id INTO v_new_board_id;

bones:=(SELECT p.bones FROM players p WHERE p.id=v_player.id);
    change_type:='PLAYED_TO_FOG';
    changed_card_id:=v_new_board_id;
    card_id:=v_hand.card_id;
    row_no:=0;
    column_no:=p_fog_column;
    RETURN NEXT;
END;
$$;

-- 22.
CREATE OR REPLACE FUNCTION sp_game_finish_play_stage(
    p_game_id INTEGER,
    p_user_id INTEGER
)
RETURNS TABLE(
    current_stage INTEGER,
    end_of_stage TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_user_id INTEGER;
    v_next_stage INTEGER;
    v_deadline TIMESTAMPTZ;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;
    IF v_game.current_stage NOT IN (2,3) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_STAGE';
END IF;

SELECT user_id INTO v_user_id
FROM players
WHERE id=CASE
             WHEN v_game.current_stage=2 THEN v_game.attack_id
             ELSE v_game.defense_id
    END;

IF v_user_id<>p_user_id THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NOT_CURRENT_PLAYER';
END IF;

    v_next_stage:=CASE WHEN v_game.current_stage=2 THEN 3 ELSE 4 END;
    v_deadline:=fn_stage_deadline(
        v_next_stage,v_game.max_time_take,v_game.max_time_set
    );

UPDATE games
SET current_stage=v_next_stage,
    end_of_stage=v_deadline
WHERE id=p_game_id;

RETURN QUERY SELECT v_next_stage,v_deadline;
END;
$$;

-- 23.
-- p_board_changes is a JSON array:
-- [{"id":123,"row":1,"column":0,"damage":3,"hp":2,"abilityState":0}, ...]
-- Only id,row,column are normally needed; the other fields let .NET persist
-- aura/evolution effects calculated during Stage 4.
CREATE OR REPLACE FUNCTION sp_game_apply_move_result(
    p_game_id INTEGER,
    p_board_changes JSONB
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_change JSONB;
    v_id INTEGER;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;
    IF v_game.current_stage<>4 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_STAGE';
END IF;
    IF jsonb_typeof(p_board_changes)<>'array' THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_BOARD_CHANGES';
END IF;

FOR v_change IN SELECT value FROM jsonb_array_elements(p_board_changes) LOOP
    v_id:=(v_change->>'id')::INTEGER;

IF NOT EXISTS(
            SELECT 1 FROM board_cards b
            WHERE b.id=v_id
              AND b.player_id IN (v_game.attack_id,v_game.defense_id)
        ) THEN
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_BOARD_CHANGES';
END IF;

UPDATE board_cards
SET row_no=COALESCE((v_change->>'row')::SMALLINT,row_no),
    column_no=COALESCE((v_change->>'column')::SMALLINT,column_no),
    damage=COALESCE((v_change->>'damage')::INTEGER,damage),
    hp=COALESCE((v_change->>'hp')::INTEGER,hp),
    ability_state=COALESCE((v_change->>'abilityState')::INTEGER,ability_state)
WHERE id=v_id;
END LOOP;

UPDATE games
SET current_stage=5,
    end_of_stage=NULL
WHERE id=p_game_id;

RETURN 5;
EXCEPTION
    WHEN unique_violation OR check_violation OR invalid_text_representation THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_BOARD_CHANGES';
END;
$$;

-- 24.
-- Combat is calculated in .NET, then atomically persisted here.
--
-- p_changes is a JSON array of operations:
-- update_board:
--   {"op":"update_board","id":1,"damage":2,"hp":1,
--    "abilityState":0,"row":1,"column":0}
-- delete_board:
--   {"op":"delete_board","id":1}
-- add_board:
--   {"op":"add_board","playerId":2,"cardId":3,
--    "sourceCardInstanceId":10,"row":1,"column":0,
--    "damage":1,"hp":1,"abilityState":0}
-- add_hand:
--   {"op":"add_hand","playerId":2,"cardId":3,
--    "sourceCardInstanceId":10}
-- set_bones:
--   {"op":"set_bones","playerId":2,"bones":5}
CREATE OR REPLACE FUNCTION sp_game_apply_attack_result(
    p_game_id INTEGER,
    p_expected_stage INTEGER,
    p_changes JSONB,
    p_new_scales_position INTEGER
)
RETURNS TABLE(
    game_ended BOOLEAN,
    current_stage INTEGER,
    winner_user_id INTEGER,
    overdamage INTEGER,
    rating_delta INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_change JSONB;
    v_op TEXT;
    v_id INTEGER;
    v_player_id INTEGER;
    v_attack_user_id INTEGER;
    v_defense_user_id INTEGER;
    v_winner_user_id INTEGER;
    v_loser_user_id INTEGER;
    v_overdamage INTEGER;
    v_delta INTEGER;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;
    IF v_game.current_stage<>p_expected_stage THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='STAGE_CHANGED';
END IF;
    IF p_expected_stage NOT IN (5,6)
       OR jsonb_typeof(p_changes)<>'array' THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END IF;

FOR v_change IN SELECT value FROM jsonb_array_elements(p_changes) LOOP
    v_op:=v_change->>'op';

IF v_op='update_board' THEN
            v_id:=(v_change->>'id')::INTEGER;

            IF NOT EXISTS(
                SELECT 1 FROM board_cards b
                WHERE b.id=v_id
                  AND b.player_id IN (v_game.attack_id,v_game.defense_id)
            ) THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END IF;

UPDATE board_cards
SET damage=COALESCE((v_change->>'damage')::INTEGER,damage),
    hp=COALESCE((v_change->>'hp')::INTEGER,hp),
    ability_state=COALESCE((v_change->>'abilityState')::INTEGER,ability_state),
    row_no=COALESCE((v_change->>'row')::SMALLINT,row_no),
    column_no=COALESCE((v_change->>'column')::SMALLINT,column_no)
WHERE id=v_id;

ELSIF v_op='delete_board' THEN
            v_id:=(v_change->>'id')::INTEGER;

            IF NOT EXISTS(
                SELECT 1 FROM board_cards b
                WHERE b.id=v_id
                  AND b.player_id IN (v_game.attack_id,v_game.defense_id)
            ) THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END IF;

DELETE FROM board_cards WHERE id=v_id;

ELSIF v_op='add_board' THEN
            v_player_id:=(v_change->>'playerId')::INTEGER;

            IF NOT fn_game_contains_player(p_game_id,v_player_id) THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END IF;

INSERT INTO board_cards(
    player_id,card_id,source_card_instance_id,
    row_no,column_no,damage,hp,ability_state
)
VALUES(
          v_player_id,
          (v_change->>'cardId')::INTEGER,
          NULLIF(v_change->>'sourceCardInstanceId','')::INTEGER,
          (v_change->>'row')::SMALLINT,
          (v_change->>'column')::SMALLINT,
          (v_change->>'damage')::INTEGER,
          (v_change->>'hp')::INTEGER,
          COALESCE((v_change->>'abilityState')::INTEGER,0)
      );

ELSIF v_op='add_hand' THEN
            v_player_id:=(v_change->>'playerId')::INTEGER;

            IF NOT fn_game_contains_player(p_game_id,v_player_id) THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END IF;

INSERT INTO hand_cards(player_id,card_id,source_card_instance_id)
VALUES(
          v_player_id,
          (v_change->>'cardId')::INTEGER,
          NULLIF(v_change->>'sourceCardInstanceId','')::INTEGER
      );

ELSIF v_op='set_bones' THEN
            v_player_id:=(v_change->>'playerId')::INTEGER;

            IF NOT fn_game_contains_player(p_game_id,v_player_id) THEN
                RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END IF;

UPDATE players
SET bones=(v_change->>'bones')::INTEGER
WHERE id=v_player_id;
ELSE
            RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END IF;
END LOOP;

UPDATE games
SET scales_position=p_new_scales_position
WHERE id=p_game_id;

-- Victory is checked only after the whole attack stage.
IF abs(p_new_scales_position)>=5 THEN
SELECT user_id INTO v_attack_user_id
FROM players WHERE id=v_game.attack_id;

SELECT user_id INTO v_defense_user_id
FROM players WHERE id=v_game.defense_id;

-- Positive scales always belong to the lower permanent UserId.
v_winner_user_id:=CASE
            WHEN p_new_scales_position>0
                THEN LEAST(v_attack_user_id,v_defense_user_id)
            ELSE GREATEST(v_attack_user_id,v_defense_user_id)
END;

        v_loser_user_id:=CASE
            WHEN v_winner_user_id=v_attack_user_id THEN v_defense_user_id
            ELSE v_attack_user_id
END;

        v_overdamage:=abs(p_new_scales_position)-5;
        v_delta:=25+v_overdamage;

UPDATE users
SET rating=rating+v_delta,
    max_rating=GREATEST(max_rating,rating+v_delta)
WHERE id=v_winner_user_id;

UPDATE users
SET rating=GREATEST(0,rating-25)
WHERE id=v_loser_user_id;

DELETE FROM games WHERE id=p_game_id;
DELETE FROM players WHERE id IN (v_game.attack_id,v_game.defense_id);

RETURN QUERY
SELECT TRUE,NULL::INTEGER,v_winner_user_id,v_overdamage,v_delta;
RETURN;
END IF;

    IF p_expected_stage=5 THEN
UPDATE games
SET current_stage=6,end_of_stage=NULL
WHERE id=p_game_id;

RETURN QUERY SELECT FALSE,6,NULL::INTEGER,0,0;
RETURN;
END IF;

    -- Full cycle is over: roles swap and the new attacker draws.
    -- A temporary NULL is impossible because both columns are NOT NULL, so
    -- swap both values in one UPDATE expression.
UPDATE games
SET attack_id=v_game.defense_id,
    defense_id=v_game.attack_id,
    current_stage=0,
    end_of_stage=fn_stage_deadline(
            0,v_game.max_time_take,v_game.max_time_set
                 )
WHERE id=p_game_id;

RETURN QUERY SELECT FALSE,0,NULL::INTEGER,0,0;

EXCEPTION
    WHEN unique_violation OR foreign_key_violation OR check_violation
      OR invalid_text_representation OR not_null_violation THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_COMBAT_RESULT';
END;
$$;

-- 25.
CREATE OR REPLACE FUNCTION sp_game_surrender(
    p_game_id INTEGER,
    p_user_id INTEGER
)
RETURNS TABLE(
    winner_user_id INTEGER,
    winner_delta INTEGER,
    loser_delta INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_attack_user INTEGER;
    v_defense_user INTEGER;
    v_winner INTEGER;
    v_loser_rating INTEGER;
    v_loser_delta INTEGER;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;

SELECT user_id INTO v_attack_user FROM players WHERE id=v_game.attack_id;
SELECT user_id INTO v_defense_user FROM players WHERE id=v_game.defense_id;

IF p_user_id NOT IN (v_attack_user,v_defense_user) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='NOT_GAME_PLAYER';
END IF;

    v_winner:=CASE
        WHEN p_user_id=v_attack_user THEN v_defense_user
        ELSE v_attack_user
END;

SELECT rating INTO v_loser_rating
FROM users
WHERE id=p_user_id
    FOR UPDATE;

v_loser_delta:=-LEAST(25,v_loser_rating);

UPDATE users
SET rating=rating+25,
    max_rating=GREATEST(max_rating,rating+25)
WHERE id=v_winner;

UPDATE users
SET rating=GREATEST(0,rating-25)
WHERE id=p_user_id;

DELETE FROM games WHERE id=p_game_id;
DELETE FROM players WHERE id IN (v_game.attack_id,v_game.defense_id);

RETURN QUERY SELECT v_winner,25,v_loser_delta;
END;
$$;

-- 26.
CREATE OR REPLACE FUNCTION fn_game_get_expired_stages(p_limit INTEGER)
RETURNS TABLE(game_id INTEGER)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_limit<1 OR p_limit>1000 THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_LIMIT';
END IF;

RETURN QUERY
SELECT g.id
FROM games g
WHERE g.current_stage IN (0,1,2,3)
  AND g.end_of_stage IS NOT NULL
  AND g.end_of_stage<=CURRENT_TIMESTAMP
ORDER BY g.end_of_stage
    LIMIT p_limit;
END;
$$;

-- 27.
-- Offline/timeout default: Squirrel -> main deck -> skip.
-- Play stages are simply finished without playing another card.
CREATE OR REPLACE FUNCTION sp_game_auto_resolve_stage(p_game_id INTEGER)
RETURNS TABLE(
    current_stage INTEGER,
    changed_hand_card_id INTEGER,
    changed_card_id INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
v_game games%ROWTYPE;
    v_player players%ROWTYPE;
    v_deck deck_cards%ROWTYPE;
    v_squirrel_card_id INTEGER;
    v_new_hand_id INTEGER;
    v_drawn_card_id INTEGER;
    v_next_stage INTEGER;
BEGIN
SELECT * INTO v_game
FROM games
WHERE id=p_game_id
    FOR UPDATE;

IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='GAME_NOT_FOUND';
END IF;
    IF v_game.current_stage NOT IN (0,1,2,3) THEN
        RAISE EXCEPTION USING ERRCODE='P0001', MESSAGE='INVALID_STAGE';
END IF;

    IF v_game.current_stage IN (2,3) THEN
        v_next_stage:=CASE WHEN v_game.current_stage=2 THEN 3 ELSE 4 END;

UPDATE games
SET current_stage=v_next_stage,
    end_of_stage=fn_stage_deadline(
            v_next_stage,v_game.max_time_take,v_game.max_time_set
                 )
WHERE id=p_game_id;

RETURN QUERY SELECT v_next_stage,NULL::INTEGER,NULL::INTEGER;
RETURN;
END IF;

SELECT p.* INTO v_player
FROM players p
WHERE p.id=CASE
               WHEN v_game.current_stage=0 THEN v_game.attack_id
               ELSE v_game.defense_id
    END
    FOR UPDATE;

IF v_player.squirrels>0 THEN
SELECT id INTO v_squirrel_card_id
FROM cards
WHERE name='Squirrel' AND NOT is_collectible
    LIMIT 1;

IF v_squirrel_card_id IS NOT NULL THEN
UPDATE players
SET squirrels=squirrels-1
WHERE id=v_player.id;

INSERT INTO hand_cards(player_id,card_id,source_card_instance_id)
VALUES(v_player.id,v_squirrel_card_id,NULL)
    RETURNING id INTO v_new_hand_id;

v_drawn_card_id:=v_squirrel_card_id;
END IF;
END IF;

    IF v_new_hand_id IS NULL THEN
SELECT * INTO v_deck
FROM deck_cards
WHERE player_id=v_player.id
ORDER BY position
    LIMIT 1
        FOR UPDATE;

IF FOUND THEN
            INSERT INTO hand_cards(player_id,card_id,source_card_instance_id)
            VALUES(v_player.id,v_deck.card_id,v_deck.source_card_instance_id)
            RETURNING id INTO v_new_hand_id;

            v_drawn_card_id:=v_deck.card_id;
DELETE FROM deck_cards WHERE id=v_deck.id;
END IF;
END IF;

    v_next_stage:=CASE WHEN v_game.current_stage=0 THEN 1 ELSE 2 END;

UPDATE games
SET current_stage=v_next_stage,
    end_of_stage=fn_stage_deadline(
            v_next_stage,v_game.max_time_take,v_game.max_time_set
                 )
WHERE id=p_game_id;

RETURN QUERY SELECT v_next_stage,v_new_hand_id,v_drawn_card_id;
END;
$$;
