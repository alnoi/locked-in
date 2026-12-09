-- +goose Up
CREATE TABLE IF NOT EXISTS task_recurrences (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES users (id),
  root_task_id uuid NOT NULL,
  rule jsonb NOT NULL,
  template jsonb NOT NULL,
  cursor integer NOT NULL CHECK (cursor >= 1),
  active boolean NOT NULL DEFAULT TRUE,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_task_recurrences_root FOREIGN KEY (owner_id, root_task_id) REFERENCES tasks (owner_id, id),
  CONSTRAINT uniq_task_recurrences_owner_id UNIQUE (owner_id, id)
);

CREATE INDEX IF NOT EXISTS idx_task_recurrences_active ON task_recurrences (owner_id)
WHERE
  active;

-- +goose Down
DROP TABLE IF EXISTS task_recurrences;
