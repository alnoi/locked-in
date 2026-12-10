-- +goose Up
CREATE TABLE IF NOT EXISTS calendar_block_exceptions (
  owner_id uuid NOT NULL REFERENCES users (id),
  block_id uuid NOT NULL,
  occurrence_date date NOT NULL,
  starts_at timestamptz NOT NULL,
  duration_minutes integer NOT NULL CONSTRAINT check_calendar_block_exceptions_duration CHECK (duration_minutes BETWEEN 1 AND 1440),
  CONSTRAINT pk_calendar_block_exceptions PRIMARY KEY (owner_id, block_id, occurrence_date),
  CONSTRAINT fk_calendar_block_exceptions_block FOREIGN KEY (owner_id, block_id) REFERENCES calendar_blocks (owner_id, id)
);

-- +goose Down
DROP TABLE IF EXISTS calendar_block_exceptions;
