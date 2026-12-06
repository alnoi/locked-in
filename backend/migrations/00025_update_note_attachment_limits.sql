-- +goose Up
ALTER TABLE comment_images
DROP CONSTRAINT IF EXISTS comment_images_position_check;

ALTER TABLE comment_images
ADD CONSTRAINT comment_images_position_check CHECK (position BETWEEN 0 AND 4);

-- +goose Down
ALTER TABLE comment_images
DROP CONSTRAINT IF EXISTS comment_images_position_check;

ALTER TABLE comment_images
ADD CONSTRAINT comment_images_position_check CHECK (position BETWEEN 0 AND 3) NOT VALID;
