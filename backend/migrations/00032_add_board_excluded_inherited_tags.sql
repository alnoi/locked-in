-- +goose Up
ALTER TABLE boards
ADD COLUMN IF NOT EXISTS excluded_inherited_tag_ids UUID[] NOT NULL DEFAULT '{}'::UUID[];

-- +goose Down
ALTER TABLE boards
DROP COLUMN IF EXISTS excluded_inherited_tag_ids;
