-- +goose Up
ALTER TABLE tasks
ADD COLUMN IF NOT EXISTS completed_at timestamptz;

UPDATE tasks AS task
SET
  completed_at = COALESCE(
    (
      SELECT
        occurrence.completed_at
      FROM
        task_occurrences occurrence
      WHERE
        occurrence.task_id = task.id
        AND occurrence.owner_id = task.owner_id
    ),
    task.updated_at
  )
WHERE
  task.completed
  AND task.completed_at IS NULL;

-- +goose Down
ALTER TABLE tasks
DROP COLUMN IF EXISTS completed_at;
