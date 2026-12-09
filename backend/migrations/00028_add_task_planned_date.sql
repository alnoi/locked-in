-- +goose Up
ALTER TABLE tasks
ADD COLUMN IF NOT EXISTS planned_date date;

-- +goose StatementBegin
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'check_tasks_planning_kind' AND conrelid = 'tasks'::regclass) THEN
    ALTER TABLE tasks ADD CONSTRAINT check_tasks_planning_kind CHECK (planned_date IS NULL OR planned_at IS NULL) NOT VALID;
  END IF;
END;
$$;

-- +goose StatementEnd
ALTER TABLE tasks VALIDATE CONSTRAINT check_tasks_planning_kind;

CREATE INDEX IF NOT EXISTS idx_tasks_owner_planned_date ON tasks (owner_id, planned_date)
WHERE
  deleted_at IS NULL
  AND planned_date IS NOT NULL;

-- +goose Down
DROP INDEX IF EXISTS idx_tasks_owner_planned_date;

ALTER TABLE tasks
DROP CONSTRAINT IF EXISTS check_tasks_planning_kind;

ALTER TABLE tasks
DROP COLUMN IF EXISTS planned_date;
