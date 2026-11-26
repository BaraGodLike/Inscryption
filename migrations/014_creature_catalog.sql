ALTER TABLE cards
    ADD COLUMN IF NOT EXISTS art_path TEXT,
    ADD COLUMN IF NOT EXISTS in_reward_pool BOOLEAN NOT NULL DEFAULT TRUE;

\ir ../spec/development_seed.sql
