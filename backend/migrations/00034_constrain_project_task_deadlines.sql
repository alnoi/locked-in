-- +goose Up
UPDATE tasks child
SET
  deadline_date = parent.deadline_date,
  deadline_at = parent.deadline_at,
  reminder_mode = CASE
    WHEN child.reminder_mode = 'alarm'
    AND child.planned_at IS NULL
    AND parent.deadline_at IS NULL THEN 'notification'
    ELSE child.reminder_mode
  END,
  updated_at = now()
FROM
  tasks parent,
  users owner
WHERE
  child.parent_id = parent.id
  AND child.owner_id = parent.owner_id
  AND owner.id = child.owner_id
  AND child.completed = FALSE
  AND child.deleted_at IS NULL
  AND parent.deleted_at IS NULL
  AND parent.parent_id IS NULL
  AND (
    parent.deadline_date IS NOT NULL
    OR parent.deadline_at IS NOT NULL
  )
  AND (
    (
      child.deadline_date IS NULL
      AND child.deadline_at IS NULL
    )
    OR COALESCE(
      child.deadline_at,
      (child.deadline_date + 1)::timestamp AT TIME ZONE COALESCE(NULLIF(owner.time_zone, ''), 'UTC')
    ) > COALESCE(
      parent.deadline_at,
      (parent.deadline_date + 1)::timestamp AT TIME ZONE COALESCE(NULLIF(owner.time_zone, ''), 'UTC')
    )
    OR (
      parent.deadline_date IS NOT NULL
      AND child.deadline_at >= (parent.deadline_date + 1)::timestamp AT TIME ZONE COALESCE(NULLIF(owner.time_zone, ''), 'UTC')
    )
  )
  AND NOT EXISTS (
    SELECT
      1
    FROM
      goose_db_version
    WHERE
      version_id = 34
      AND is_applied
  );

-- +goose Down
SELECT
  1;
