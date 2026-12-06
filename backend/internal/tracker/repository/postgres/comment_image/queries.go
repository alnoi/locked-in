package comment_image

const metadataQuery = `-- getCommentImages
SELECT
  id,
  comment_id,
  content_type,
  file_name,
  octet_length(data) AS byte_size
FROM
  comment_images
WHERE
  owner_id = @scope
  AND comment_id = ANY (@comment_ids)
  AND (
    @include_deleted
    OR deleted_at IS NULL
  )
ORDER BY
  comment_id,
  position,
  id`
const dataQuery = `-- getCommentImageData
SELECT
  id,
  comment_id,
  content_type,
  file_name,
  octet_length(data) AS byte_size,
  data
FROM
  comment_images
WHERE
  owner_id = @scope
  AND comment_id = @comment_id
  AND id = @id
  AND deleted_at IS NULL`
const hideQuery = `-- hideCommentImages
UPDATE comment_images
SET
  deleted_at = now()
WHERE
  owner_id = @scope
  AND comment_id = @comment_id
  AND deleted_at IS NULL`
const restoreQuery = `-- restoreCommentImage
UPDATE comment_images
SET
  deleted_at = NULL,
  position = @position
WHERE
  owner_id = @scope
  AND comment_id = @comment_id
  AND id = @id`
const insertQuery = `-- insertCommentImage
INSERT INTO
  comment_images AS current (
    id,
    owner_id,
    comment_id,
    position,
    content_type,
    file_name,
    data
  )
VALUES
  (
    @id,
    @scope,
    @comment_id,
    @position,
    @content_type,
    @file_name,
    @data
  )
ON CONFLICT (id) DO UPDATE
SET
  deleted_at = NULL,
  position = EXCLUDED.position
WHERE
  current.owner_id = EXCLUDED.owner_id
  AND current.comment_id = EXCLUDED.comment_id
  AND current.data = EXCLUDED.data
  AND current.content_type = EXCLUDED.content_type
  AND current.file_name = EXCLUDED.file_name`
