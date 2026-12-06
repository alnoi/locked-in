-- +goose Up
ALTER TABLE task_tags
ADD COLUMN IF NOT EXISTS is_inherited boolean NOT NULL DEFAULT FALSE;

UPDATE task_tags child_tag
SET
  is_inherited = TRUE
FROM
  tasks child,
  task_tags parent_tag
WHERE
  child.id = child_tag.task_id
  AND child.owner_id = child_tag.owner_id
  AND child.parent_id = parent_tag.task_id
  AND child.owner_id = parent_tag.owner_id
  AND child_tag.tag_id = parent_tag.tag_id
  AND NOT child_tag.is_inherited
  AND NOT EXISTS (
    SELECT
      1
    FROM
      goose_db_version
    WHERE
      version_id = 20
      AND is_applied
  );

-- +goose Down
DELETE FROM task_tags
WHERE
  is_inherited;

INSERT INTO
  task_tags (owner_id, task_id, tag_id)
SELECT
  child.owner_id,
  child.id,
  parent_tag.tag_id
FROM
  tasks child
  JOIN task_tags parent_tag ON parent_tag.task_id = child.parent_id
  AND parent_tag.owner_id = child.owner_id
WHERE
  NOT parent_tag.is_inherited
ON CONFLICT DO NOTHING;

ALTER TABLE task_tags
DROP COLUMN IF EXISTS is_inherited;
