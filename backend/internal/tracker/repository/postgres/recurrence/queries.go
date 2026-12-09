package recurrence

const getSeriesQuery = `-- getTaskRecurrences
SELECT
  id,
  owner_id,
  root_task_id,
  rule,
  template,
  cursor,
  active,
  updated_at
FROM
  task_recurrences
WHERE
  owner_id = @scope
  AND (
    @id::uuid IS NULL
    OR id = @id
  )
  AND (
    NOT @active
    OR active
  )
ORDER BY
  id`
const putSeriesQuery = `-- putTaskRecurrence
INSERT INTO
  task_recurrences (
    id,
    owner_id,
    root_task_id,
    rule,
    template,
    cursor,
    active
  )
VALUES
  (
    @id,
    @scope,
    @root,
    @rule,
    @template,
    @cursor,
    @active
  )
ON CONFLICT (id) DO UPDATE
SET
  rule = EXCLUDED.rule,
  template = EXCLUDED.template,
  cursor = EXCLUDED.cursor,
  active = EXCLUDED.active,
  updated_at = now()
WHERE
  task_recurrences.owner_id = EXCLUDED.owner_id
  AND task_recurrences.root_task_id = EXCLUDED.root_task_id`
const getOccurrencesQuery = `-- getTaskOccurrences
SELECT
  o.owner_id,
  o.task_id,
  o.series_id,
  o.occurrence_index,
  o.occurrence_date,
  o.completed_at,
  o.removed_by_series,
  o.skipped,
  o.is_exception,
  (t.deleted_at IS NOT NULL) AS deleted,
  t.completed,
  t.updated_at
FROM
  task_occurrences o
  JOIN tasks t ON t.id = o.task_id
  AND t.owner_id = o.owner_id
WHERE
  o.owner_id = @scope
  AND (
    @series::uuid IS NULL
    OR o.series_id = @series
  )
  AND (
    @index::integer IS NULL
    OR o.occurrence_index = @index
  )
  AND (
    @all_tasks
    OR o.task_id = ANY (@tasks::UUID[])
  )
ORDER BY
  o.occurrence_index`
const putOccurrenceQuery = `-- putTaskOccurrence
INSERT INTO
  task_occurrences (
    task_id,
    owner_id,
    series_id,
    occurrence_index,
    occurrence_date,
    completed_at,
    removed_by_series,
    skipped,
    is_exception
  )
VALUES
  (
    @task,
    @scope,
    @series,
    @index,
    @date,
    @completed_at,
    @removed,
    @skipped,
    @exception
  )
ON CONFLICT (task_id) DO UPDATE
SET
  series_id = EXCLUDED.series_id,
  occurrence_index = EXCLUDED.occurrence_index,
  occurrence_date = EXCLUDED.occurrence_date,
  completed_at = EXCLUDED.completed_at,
  removed_by_series = EXCLUDED.removed_by_series,
  skipped = EXCLUDED.skipped,
  is_exception = EXCLUDED.is_exception
WHERE
  task_occurrences.owner_id = EXCLUDED.owner_id`
const detachQuery = `-- detachTaskOccurrence
DELETE FROM task_occurrences
WHERE
  owner_id = @scope
  AND task_id = @task`
