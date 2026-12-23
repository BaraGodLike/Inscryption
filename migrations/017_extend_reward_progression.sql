-- Append to the original progression so existing award IDs and claims stay valid.
DO $$
BEGIN
    LOCK TABLE awards IN SHARE ROW EXCLUSIVE MODE;

    IF ARRAY(SELECT rating FROM awards ORDER BY id) = ARRAY[25, 75, 125]
       AND ARRAY(SELECT type FROM awards ORDER BY id) = ARRAY['ADD', 'DELETE', 'ADD']::award_type[] THEN
        INSERT INTO awards (rating, type)
        SELECT rating,
            CASE WHEN (rating - 75) % 200 = 0 THEN 'DELETE' ELSE 'ADD' END::award_type
        FROM (
            SELECT generate_series(175, 975, 50) AS rating
            UNION ALL
            SELECT 1000
        ) AS milestones
        ORDER BY rating;
    END IF;
END;
$$;
