-- +goose Up
CREATE TABLE IF NOT EXISTS comment_images (
  id uuid PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES users (id),
  comment_id uuid NOT NULL,
  position integer NOT NULL CHECK (position BETWEEN 0 AND 3),
  content_type text NOT NULL CHECK (content_type IN ('image/jpeg', 'image/png')),
  file_name text NOT NULL CHECK (length(file_name) BETWEEN 1 AND 255),
  data bytea NOT NULL CHECK (octet_length(data) BETWEEN 1 AND 524288),
  deleted_at timestamptz,
  CONSTRAINT fk_comment_images_comment FOREIGN KEY (owner_id, comment_id) REFERENCES comments (owner_id, id)
);

CREATE INDEX IF NOT EXISTS idx_comment_images_comment ON comment_images (owner_id, comment_id)
WHERE
  deleted_at IS NULL;

-- +goose Down
DROP TABLE IF EXISTS comment_images;
