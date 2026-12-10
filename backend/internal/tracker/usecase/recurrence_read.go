package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) decorateRecurrences(ctx context.Context, scope *uuid.UUID, items []models.Task) ([]models.Task, error) {
	if len(items) == 0 || u.dependencies.Recurrences == nil {
		return items, nil
	}
	ids := make([]uuid.UUID, 0, len(items))
	for _, item := range items {
		ids = append(ids, item.ID)
	}
	occurrences, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, TaskIDs: ids})
	if err != nil {
		return nil, err
	}
	if len(occurrences) == 0 {
		return items, nil
	}
	series, err := u.dependencies.Recurrences.GetSeries(ctx, models.SeriesFilters{Scope: scope})
	if err != nil {
		return nil, err
	}
	bySeries := map[uuid.UUID]models.TaskSeries{}
	for _, value := range series {
		bySeries[value.ID] = value
	}
	byTask := map[uuid.UUID]models.TaskOccurrence{}
	for _, value := range occurrences {
		byTask[value.TaskID] = value
	}
	for i := range items {
		occ, ok := byTask[items[i].ID]
		if !ok {
			continue
		}
		value, ok := bySeries[occ.SeriesID]
		if !ok {
			continue
		}
		template := value.Template
		template.Recurrence = nil
		items[i].Recurrence = &models.TaskRecurrence{SeriesID: value.ID, Rule: value.Rule, Date: occ.Date, Index: occ.Index, CompletedAt: occ.CompletedAt, Skipped: occ.Skipped, Exception: occ.Exception, Active: value.Active, Template: &template}
	}
	return items, nil
}
func (u *UseCase) markOccurrenceException(ctx context.Context, scope *uuid.UUID, id uuid.UUID) error {
	if u.dependencies.Recurrences == nil {
		return nil
	}
	values, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, TaskIDs: []uuid.UUID{id}})
	if err != nil {
		return err
	}
	for _, value := range values {
		value.Exception = true
		if err := u.dependencies.Recurrences.PutOccurrence(ctx, scope, value); err != nil {
			return err
		}
	}
	return nil
}
