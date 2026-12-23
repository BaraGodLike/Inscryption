\set ON_ERROR_STOP on
-- Only initialise the baseline on a fresh database. The incremental scripts
-- below are deliberately safe to reapply to databases already at 001–019.
SELECT to_regclass('public.users') IS NULL AS fresh_database \gset
\if :fresh_database
    \ir ../tables.sql
\else
    \ir ../migrations/008_lobby_access.sql
    \ir ../migrations/009_lobby_invitations.sql
    \ir ../migrations/010_game_play.sql
    \ir ../migrations/011_game_turn_commands.sql
    \ir ../migrations/012_lobby_preserve_host_ready.sql
    \ir ../migrations/013_game_pause.sql
    BEGIN;
    \ir ../migrations/014_creature_catalog.sql
    \ir ../migrations/015_reward_progression.sql
    \ir ../migrations/016_card_balance.sql
    \ir ../migrations/017_extend_reward_progression.sql
    \ir ../migrations/018_limit_concurrent_matches.sql
    \ir ../migrations/019_adjust_hyena_and_otter_costs.sql
    COMMIT;
\endif

SELECT count(*) = 6 AS starter_ready FROM starter_deck \gset
\if :starter_ready
    \echo 'Database is ready.'
\else
    DO $$ BEGIN
        RAISE EXCEPTION 'The existing catalog has no complete starter deck. Configure six starter_deck positions before starting.';
    END $$;
\endif
