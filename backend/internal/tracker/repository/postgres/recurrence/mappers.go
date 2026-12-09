package recurrence

import (
	"encoding/json"
	"fmt"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func mapSeries(value seriesEntity) (models.TaskSeries, error) {
	out := models.TaskSeries{ID: value.ID, OwnerID: value.OwnerID, RootTaskID: value.RootTaskID, Cursor: value.Cursor, Active: value.Active, UpdatedAt: value.UpdatedAt}
	if err := json.Unmarshal(value.Rule, &out.Rule); err != nil {
		return out, fmt.Errorf("decode recurrence rule: %w", err)
	}
	if err := json.Unmarshal(value.Template, &out.Template); err != nil {
		return out, fmt.Errorf("decode recurrence template: %w", err)
	}
	return out, nil
}
func mapOccurrence(value occurrenceEntity) models.TaskOccurrence {
	return models.TaskOccurrence{RemovedBySeries: value.RemovedBySeries, CompletedAt: value.CompletedAt, OwnerID: value.OwnerID, TaskID: value.TaskID, SeriesID: value.SeriesID, Index: value.Index, Date: value.Date.Format("2006-01-02"), Skipped: value.Skipped, Exception: value.Exception, Deleted: value.Deleted, Completed: value.Completed, UpdatedAt: value.UpdatedAt}
}
