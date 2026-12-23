CREATE OR REPLACE FUNCTION fn_check_match_capacity()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    -- Serialize admissions across all application instances.
    PERFORM pg_advisory_xact_lock(101535, 10);
    IF (SELECT count(*) FROM games) >= 10 THEN
        RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = 'MATCH_CAPACITY_REACHED';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER check_match_capacity_on_start
BEFORE INSERT ON games FOR EACH ROW
EXECUTE FUNCTION fn_check_match_capacity();

CREATE OR REPLACE TRIGGER check_match_capacity_on_create
BEFORE INSERT ON lobbies FOR EACH ROW
EXECUTE FUNCTION fn_check_match_capacity();

CREATE OR REPLACE TRIGGER check_match_capacity_on_join
BEFORE UPDATE OF guest_id ON lobbies FOR EACH ROW
WHEN (NEW.guest_id IS NOT NULL AND NEW.guest_id IS DISTINCT FROM OLD.guest_id)
EXECUTE FUNCTION fn_check_match_capacity();
