-- Local synthetic rehearsal for PostgreSQL 16. Run with psql -X -f weekly-groceries.sql.
-- Reads inline fixtures only. Each offer is a distinct accepted grant in the canonical
-- input. Letters stand in for restricted participant keys. Nothing here is a sync job.
WITH accepted(offer_no, person, decided_at, category) AS (
  VALUES
    ( 1, 'A', TIMESTAMPTZ '2026-12-02 12:00Z', 'groceries'),
    ( 2, 'B', TIMESTAMPTZ '2026-12-02 13:00Z', 'groceries'),
    ( 3, 'C', TIMESTAMPTZ '2026-12-03 09:00Z', 'groceries'),
    ( 4, 'D', TIMESTAMPTZ '2026-12-03 10:00Z', 'groceries'),
    ( 5, 'E', TIMESTAMPTZ '2026-12-04 08:00Z', 'groceries'),
    ( 6, 'F', TIMESTAMPTZ '2026-12-04 09:00Z', 'groceries'),
    ( 7, 'A', TIMESTAMPTZ '2026-12-05 17:00Z', 'groceries'),
    ( 8, 'B', TIMESTAMPTZ '2026-12-06 20:00Z', 'groceries'),
    ( 9, 'F', TIMESTAMPTZ '2026-12-06 21:00Z', 'dining'),
    (10, 'C', TIMESTAMPTZ '2026-12-07 00:00Z', 'groceries')
),
-- Simulate four independent states of the same fixed question. The last state
-- models the release hold after invalidating an already disclosed answer.
scenarios(run, as_of, erased_people, indexes_current, release_allowed) AS (
  VALUES
    ('01 complete',       TIMESTAMPTZ '2026-12-07 01:00Z', ARRAY[]::text[], true,  true),
    ('02 small group',    TIMESTAMPTZ '2026-12-07 01:00Z', ARRAY['E','F'], true,  true),
    ('03 index behind',   TIMESTAMPTZ '2026-12-07 01:00Z', ARRAY[]::text[], false, true),
    ('04 revised release',TIMESTAMPTZ '2026-12-07 02:00Z', ARRAY['A'],     true,  false)
),
eligible AS (
  SELECT s.run, a.offer_no, a.person
  FROM scenarios s
  JOIN accepted a ON a.decided_at >= TIMESTAMPTZ '2026-11-30 00:00Z'
                 AND a.decided_at <  TIMESTAMPTZ '2026-12-07 00:00Z'
  WHERE a.category = 'groceries'
    AND a.decided_at + INTERVAL '720 hours' > s.as_of
    AND a.person <> ALL(s.erased_people)
),
metrics AS (
  SELECT s.run, s.indexes_current, s.release_allowed,
         count(e.offer_no) AS contributions, count(DISTINCT e.person) AS contributors
  FROM scenarios s LEFT JOIN eligible e USING (run)
  GROUP BY s.run, s.indexes_current, s.release_allowed
)
SELECT run,
       CASE WHEN indexes_current AND release_allowed AND contributors >= 5
            THEN contributions END AS model_visible_count
FROM metrics
ORDER BY run;
