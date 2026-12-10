-- +goose Up
CREATE TABLE IF NOT EXISTS task_occurrences (
  task_id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES users (id),
  series_id uuid NOT NULL,
  occurrence_index integer NOT NULL CHECK (occurrence_index >= 0),
  occurrence_date date NOT NULL,
  completed_at timestamptz,
  removed_by_series boolean NOT NULL DEFAULT FALSE,
  skipped boolean NOT NULL DEFAULT FALSE,
  is_exception boolean NOT NULL DEFAULT FALSE,
  CONSTRAINT fk_task_occurrences_task FOREIGN KEY (owner_id, task_id) REFERENCES tasks (owner_id, id),
  CONSTRAINT fk_task_occurrences_series FOREIGN KEY (owner_id, series_id) REFERENCES task_recurrences (owner_id, id),
  CONSTRAINT uniq_task_occurrences_series_index UNIQUE (series_id, occurrence_index)
);

CREATE INDEX IF NOT EXISTS idx_task_occurrences_owner_series ON task_occurrences (owner_id, series_id);

-- +goose Down
DROP TABLE IF EXISTS task_occurrences;
