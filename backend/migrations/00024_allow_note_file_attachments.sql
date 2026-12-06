-- +goose Up
ALTER TABLE comment_images
DROP CONSTRAINT IF EXISTS comment_images_content_type_check;

ALTER TABLE comment_images
DROP CONSTRAINT IF EXISTS comment_images_data_check;

ALTER TABLE comment_images
ADD CONSTRAINT comment_images_content_type_check CHECK (length(content_type) BETWEEN 1 AND 255);

ALTER TABLE comment_images
ADD CONSTRAINT comment_images_data_check CHECK (octet_length(data) BETWEEN 0 AND 10485760);

-- +goose Down
ALTER TABLE comment_images
DROP CONSTRAINT IF EXISTS comment_images_content_type_check;

ALTER TABLE comment_images
DROP CONSTRAINT IF EXISTS comment_images_data_check;

ALTER TABLE comment_images
ADD CONSTRAINT comment_images_content_type_check CHECK (content_type IN ('image/jpeg', 'image/png')) NOT VALID;

ALTER TABLE comment_images
ADD CONSTRAINT comment_images_data_check CHECK (octet_length(data) BETWEEN 1 AND 524288) NOT VALID;
