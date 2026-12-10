-- +goose Up
CREATE TABLE IF NOT EXISTS calendar_blocks (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES users (id),
  title text NOT NULL CONSTRAINT check_calendar_blocks_title CHECK (
    length(trim(title)) > 0
    AND length(title) <= 300
  ),
  kind text NOT NULL CONSTRAINT check_calendar_blocks_kind CHECK (kind IN ('sleep', 'lunch', 'custom')),
  starts_at timestamptz NOT NULL,
  duration_minutes integer NOT NULL CONSTRAINT check_calendar_blocks_duration CHECK (duration_minutes BETWEEN 1 AND 1440),
  weekdays INTEGER[] NOT NULL DEFAULT '{}',
  time_zone text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz,
  CONSTRAINT uniq_calendar_blocks_owner_id UNIQUE (owner_id, id),
  CONSTRAINT check_calendar_blocks_weekdays CHECK (weekdays <@ ARRAY[1, 2, 3, 4, 5, 6, 7]::INTEGER[])
);

CREATE INDEX IF NOT EXISTS idx_calendar_blocks_owner_start ON calendar_blocks (owner_id, starts_at)
WHERE
  deleted_at IS NULL;

-- +goose Down
DROP TABLE IF EXISTS calendar_blocks;
