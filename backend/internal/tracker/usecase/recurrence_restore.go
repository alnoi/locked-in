package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) restoreRecurrenceFuture(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.Task, error) {
	selected, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, TaskIDs: []uuid.UUID{id}})
	if err != nil {
		return models.Task{}, err
	}
	if len(selected) != 1 {
		return models.Task{}, apperr.ErrNotFound()
	}
	occ := selected[0]
	if err := models.ValidateTaskEditable(models.Task{Completed: occ.Completed}); err != nil {
		return models.Task{}, err
	}
	series, err := u.dependencies.Recurrences.GetSeries(ctx, models.SeriesFilters{Scope: scope, ID: &occ.SeriesID})
	if err != nil {
		return models.Task{}, err
	}
	if len(series) != 1 {
		return models.Task{}, apperr.ErrNotFound()
	}
	values, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, SeriesID: &occ.SeriesID})
	if err != nil {
		return models.Task{}, err
	}
	for _, value := range values {
		if value.Index < occ.Index || !value.RemovedBySeries {
			continue
		}
		if err := u.dependencies.Tasks.RestoreTask(ctx, scope, value.TaskID); err != nil {
			return models.Task{}, err
		}
		task, err := u.GetTask(ctx, scope, value.TaskID)
		if err != nil {
			return models.Task{}, err
		}
		if err := u.validateTask(ctx, scope, task); err != nil {
			return models.Task{}, err
		}
		value.RemovedBySeries = false
		if err := u.dependencies.Recurrences.PutOccurrence(ctx, scope, value); err != nil {
			return models.Task{}, err
		}
	}
	series[0].Active = true
	if err := u.dependencies.Recurrences.PutSeries(ctx, scope, series[0]); err != nil {
		return models.Task{}, err
	}
	return u.GetTask(ctx, scope, id)
}
