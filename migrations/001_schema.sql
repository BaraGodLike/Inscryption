-- ============================================================================
-- Inscryption-like card game
-- PostgreSQL initial migration
--
-- Conventions:
--   * snake_case
--   * TIMESTAMPTZ for absolute timestamps
--   * read operations are PostgreSQL functions
--   * write operations are also implemented as functions where a typed result
--     is useful for Dapper; they remain atomic inside the caller transaction
--   * only active games are stored; a finished game is deleted
--   * row_no = 0 => Fog, row_no = 1 => Battle
-- ============================================================================


CREATE TYPE award_type AS ENUM ('ADD', 'DELETE');
CREATE TYPE card_cost_type AS ENUM ('BLOOD', 'BONES', 'NOTHING');

CREATE TABLE card_rarity_weights
(
    rarity SMALLINT PRIMARY KEY CHECK (rarity BETWEEN 0 AND 3),
    weight INTEGER NOT NULL CHECK (weight > 0)
);

INSERT INTO card_rarity_weights (rarity, weight)
VALUES (0,70), (1,25), (2,4), (3,1);

CREATE TABLE cards
(
    id SERIAL PRIMARY KEY,
    name VARCHAR(32) NOT NULL UNIQUE,
    damage INTEGER NOT NULL CHECK (damage >= 0),
    hp SMALLINT NOT NULL CHECK (hp > 0),
    cost SMALLINT NOT NULL CHECK (cost >= 0),
    type_cost card_cost_type NOT NULL,
    is_collectible BOOLEAN NOT NULL DEFAULT TRUE,
    rarity SMALLINT NOT NULL DEFAULT 0
        REFERENCES card_rarity_weights(rarity)
);

CREATE TABLE abilities
(
    id SERIAL PRIMARY KEY,
    name VARCHAR(32) NOT NULL UNIQUE,
    description TEXT NOT NULL
);

CREATE TABLE card_abilities
(
    card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE,
    ability_id INTEGER NOT NULL REFERENCES abilities(id) ON DELETE CASCADE,
    PRIMARY KEY (card_id, ability_id)
);

CREATE TABLE cubs
(
    cub_id INTEGER PRIMARY KEY REFERENCES cards(id) ON DELETE CASCADE,
    parent_id INTEGER NOT NULL UNIQUE REFERENCES cards(id) ON DELETE CASCADE,
    CHECK (cub_id <> parent_id)
);

CREATE TABLE starter_deck
(
    position SMALLINT PRIMARY KEY CHECK (position BETWEEN 1 AND 6),
    card_id INTEGER NOT NULL REFERENCES cards(id)
);

CREATE TABLE awards
(
    id SERIAL PRIMARY KEY,
    rating INTEGER NOT NULL CHECK (rating >= 0),
    type award_type NOT NULL
);

CREATE INDEX ix_awards_rating_id ON awards(rating, id);

CREATE TABLE users
(
    id SERIAL PRIMARY KEY,
    nickname VARCHAR(16) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    rating INTEGER NOT NULL DEFAULT 0 CHECK (rating >= 0),
    max_rating INTEGER NOT NULL DEFAULT 0 CHECK (max_rating >= 0),
    last_award_id INTEGER NULL REFERENCES awards(id) ON DELETE SET NULL,
    CHECK (max_rating >= rating)
);

CREATE TABLE refresh_tokens
(
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_hash BYTEA NOT NULL UNIQUE CHECK (octet_length(token_hash) = 32),
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ NULL
);

CREATE INDEX ix_refresh_tokens_user_id ON refresh_tokens(user_id);
CREATE INDEX ix_refresh_tokens_active ON refresh_tokens(token_hash)
    WHERE revoked_at IS NULL;

CREATE TABLE card_instances
(
    id SERIAL PRIMARY KEY,
    card_id INTEGER NOT NULL REFERENCES cards(id),
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE
);

CREATE INDEX ix_card_instances_user_id ON card_instances(user_id);
CREATE INDEX ix_card_instances_user_card ON card_instances(user_id, card_id);

CREATE TABLE players_awards_cards
(
    award_id INTEGER NOT NULL REFERENCES awards(id) ON DELETE CASCADE,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE,
    PRIMARY KEY (award_id, user_id, card_id)
);

CREATE TABLE lobbies
(
    host_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    guest_id INTEGER NULL REFERENCES users(id),
    is_closed BOOLEAN NOT NULL DEFAULT FALSE,
    sec_to_take_card INTEGER NULL CHECK (sec_to_take_card IS NULL OR sec_to_take_card > 0),
    sec_to_set_up_card INTEGER NULL CHECK (sec_to_set_up_card IS NULL OR sec_to_set_up_card > 0),
    host_ready BOOLEAN NOT NULL DEFAULT FALSE,
    guest_ready BOOLEAN NOT NULL DEFAULT FALSE,
    UNIQUE (guest_id),
    CHECK (guest_id IS NULL OR guest_id <> host_id)
);

CREATE TABLE players
(
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    squirrels INTEGER NOT NULL DEFAULT 0 CHECK (squirrels >= 0),
    bones INTEGER NOT NULL DEFAULT 0 CHECK (bones >= 0)
);

CREATE INDEX ix_players_user_id ON players(user_id);

CREATE TABLE games
(
    id SERIAL PRIMARY KEY,
    attack_id INTEGER NOT NULL UNIQUE REFERENCES players(id) ON DELETE CASCADE,
    defense_id INTEGER NOT NULL UNIQUE REFERENCES players(id) ON DELETE CASCADE,
    max_time_take INTEGER NULL CHECK (max_time_take IS NULL OR max_time_take > 0),
    max_time_set INTEGER NULL CHECK (max_time_set IS NULL OR max_time_set > 0),
    current_stage INTEGER NOT NULL CHECK (current_stage BETWEEN 0 AND 6),
    end_of_stage TIMESTAMPTZ NULL,
    scales_position INTEGER NOT NULL DEFAULT 0,
    CHECK (attack_id <> defense_id)
);

CREATE INDEX ix_games_end_of_stage ON games(end_of_stage)
    WHERE end_of_stage IS NOT NULL;

CREATE TABLE hand_cards
(
    id SERIAL PRIMARY KEY,
    player_id INTEGER NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    card_id INTEGER NOT NULL REFERENCES cards(id),
    source_card_instance_id INTEGER NULL
        REFERENCES card_instances(id) ON DELETE SET NULL
);

CREATE INDEX ix_hand_cards_player_id ON hand_cards(player_id);

CREATE TABLE deck_cards
(
    id SERIAL PRIMARY KEY,
    player_id INTEGER NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    card_id INTEGER NOT NULL REFERENCES cards(id),
    source_card_instance_id INTEGER NULL
        REFERENCES card_instances(id) ON DELETE SET NULL,
    position INTEGER NOT NULL CHECK (position > 0),
    UNIQUE (player_id, position)
);

CREATE INDEX ix_deck_cards_player_id ON deck_cards(player_id);

CREATE TABLE board_cards
(
    id SERIAL PRIMARY KEY,
    player_id INTEGER NOT NULL REFERENCES players(id) ON DELETE CASCADE,
    card_id INTEGER NOT NULL REFERENCES cards(id),
    source_card_instance_id INTEGER NULL
        REFERENCES card_instances(id) ON DELETE SET NULL,
    row_no SMALLINT NOT NULL CHECK (row_no IN (0,1)),
    column_no SMALLINT NOT NULL CHECK (column_no BETWEEN 0 AND 3),
    damage INTEGER NOT NULL CHECK (damage >= 0),
    ability_state INTEGER NOT NULL DEFAULT 0,
    hp INTEGER NOT NULL,
    UNIQUE (player_id, row_no, column_no)
);

CREATE INDEX ix_board_cards_player_id ON board_cards(player_id);

