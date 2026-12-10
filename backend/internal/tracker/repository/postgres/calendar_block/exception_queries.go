package calendar_block

const selectExceptionsQuery = `-- selectCalendarBlockExceptions
SELECT
  block_id,
  occurrence_date,
  starts_at,
  duration_minutes
FROM
  calendar_block_exceptions
WHERE
  owner_id = @scope
  AND block_id = ANY (@ids::UUID[])
ORDER BY
  occurrence_date`
const putExceptionQuery = `-- putCalendarBlockException
INSERT INTO
  calendar_block_exceptions (
    owner_id,
    block_id,
    occurrence_date,
    starts_at,
    duration_minutes
  )
VALUES
  (@scope, @id, @date, @starts_at, @duration)
ON CONFLICT (owner_id, block_id, occurrence_date) DO UPDATE
SET
  starts_at = EXCLUDED.starts_at,
  duration_minutes = EXCLUDED.duration_minutes`
const deleteExceptionQuery = `-- deleteCalendarBlockException
DELETE FROM calendar_block_exceptions
WHERE
  owner_id = @scope
  AND block_id = @id
  AND occurrence_date = @date`
