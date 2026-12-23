-- PostgreSQL migration entrypoint.
-- Execute this file with psql; the included files run in dependency order
-- inside one transaction.

BEGIN;

\ir migrations/001_schema.sql
\ir migrations/002_triggers_and_helpers.sql
\ir migrations/003_auth_and_users.sql
\ir migrations/004_lobbies.sql
\ir migrations/005_games.sql
\ir migrations/006_rewards.sql
\ir migrations/007_seed_templates.sql
\ir migrations/008_lobby_access.sql
\ir migrations/009_lobby_invitations.sql
\ir migrations/010_game_play.sql
\ir migrations/011_game_turn_commands.sql
\ir migrations/012_lobby_preserve_host_ready.sql
\ir migrations/013_game_pause.sql
\ir migrations/014_creature_catalog.sql
\ir migrations/015_reward_progression.sql
\ir migrations/016_card_balance.sql
\ir migrations/017_extend_reward_progression.sql
\ir migrations/018_limit_concurrent_matches.sql
\ir migrations/019_adjust_hyena_and_otter_costs.sql

COMMIT;

