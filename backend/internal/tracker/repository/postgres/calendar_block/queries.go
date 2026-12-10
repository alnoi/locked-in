package calendar_block

const selectQuery = `-- selectCalendarBlocks
SELECT
  id,
  owner_id,
  title,
  kind,
  starts_at,
  duration_minutes,
  weekdays,
  time_zone,
  created_at,
  updated_at
FROM
  calendar_blocks
WHERE
  owner_id = @scope
  AND deleted_at IS NULL
  AND (
    @id::uuid IS NULL
    OR id = @id
  )
ORDER BY
  starts_at,
  id`
const createQuery = `-- createCalendarBlock
INSERT INTO
  calendar_blocks (
    id,
    owner_id,
    title,
    kind,
    starts_at,
    duration_minutes,
    weekdays,
    time_zone
  )
VALUES
  (
    @id,
    @scope,
    @title,
    @kind,
    @starts_at,
    @duration_minutes,
    @weekdays,
    @time_zone
  )
RETURNING
  id,
  owner_id,
  title,
  kind,
  starts_at,
  duration_minutes,
  weekdays,
  time_zone,
  created_at,
  updated_at`
const updateQuery = `-- updateCalendarBlock
UPDATE calendar_blocks
SET
  title = @title,
  kind = @kind,
  starts_at = @starts_at,
  duration_minutes = @duration_minutes,
  weekdays = @weekdays,
  time_zone = @time_zone,
  updated_at = now()
WHERE
  owner_id = @scope
  AND id = @id
  AND deleted_at IS NULL
RETURNING
  id,
  owner_id,
  title,
  kind,
  starts_at,
  duration_minutes,
  weekdays,
  time_zone,
  created_at,
  updated_at`
const deleteQuery = `-- deleteCalendarBlock
UPDATE calendar_blocks
SET
  deleted_at = now(),
  updated_at = now()
WHERE
  owner_id = @scope
  AND id = @id
  AND deleted_at IS NULL`
const restoreQuery = `-- restoreCalendarBlock
UPDATE calendar_blocks
SET
  deleted_at = NULL,
  updated_at = now()
WHERE
  owner_id = @scope
  AND id = @id
RETURNING
  id,
  owner_id,
  title,
  kind,
  starts_at,
  duration_minutes,
  weekdays,
  time_zone,
  created_at,
  updated_at`
