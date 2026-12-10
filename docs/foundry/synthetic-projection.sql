-- Run in UTC. pilot_receipts is an append-only, category-free delivery ledger.
-- pilot_events is the restricted, finite-retention synthetic payload dataset.
WITH progress AS (
  SELECT studyId, recordId,
         CASE WHEN COUNT(DISTINCT attempt) = MAX(attempt) THEN MAX(attempt) ELSE 0 END AS lastAttempt,
         MAX(CASE WHEN operation = 'delete' THEN 1 ELSE 0 END) AS sawDelete,
         MIN(CAST(retainUntil AS TIMESTAMP)) AS originalDeadline
  FROM pilot_receipts
  WHERE studyId = 'synthetic-purchase-category-v1' AND attempt >= 1 AND operation IN ('upsert', 'delete')
  GROUP BY studyId, recordId
),
approved AS (
  SELECT studyId, recordId, MIN(purchase_category) AS category
  FROM pilot_events
  WHERE studyId = 'synthetic-purchase-category-v1' AND operation = 'upsert'
    AND termsVersion = 'purchase-category-v1' AND purpose = 'First-party purchase category research'
    AND recipient = 'Molterra' AND purchase_category = 'groceries' AND attempt >= 1
  GROUP BY studyId, recordId
),
projection AS (
  SELECT p.studyId, p.recordId, p.lastAttempt, a.category, (p.sawDelete = 1) AS tombstoned,
         (p.sawDelete = 1 OR p.originalDeadline IS NULL OR p.originalDeadline <= CURRENT_TIMESTAMP) AS deleted
  FROM progress p LEFT JOIN approved a ON a.studyId = p.studyId AND a.recordId = p.recordId
)
SELECT studyId, recordId,
       CASE WHEN NOT deleted AND category IS NULL THEN 0 ELSE lastAttempt END AS lastAttempt,
       deleted, tombstoned,
       CASE WHEN deleted THEN NULL ELSE category END AS purchaseCategory
FROM projection
