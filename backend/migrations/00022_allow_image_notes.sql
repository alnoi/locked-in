-- +goose Up
ALTER TABLE comments
DROP CONSTRAINT IF EXISTS check_comments_text;

ALTER TABLE comments
ADD CONSTRAINT check_comments_text CHECK (length(text) <= 20000);

-- +goose Down
ALTER TABLE comments
DROP CONSTRAINT IF EXISTS check_comments_text;

ALTER TABLE comments
ADD CONSTRAINT check_comments_text CHECK (length(btrim(text)) > 0) NOT VALID;
