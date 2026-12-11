package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) ApplyPlanning(ctx context.Context, scope *uuid.UUID, in models.ApplyPlanningIn) (models.PlanningResult, error) {
	result := models.PlanningResult{Before: []models.Task{}, After: []models.Task{}}
	if len(in.Changes) == 0 || len(in.Changes) > 100 {
		return result, apperr.ErrValidation()
	}
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		seen := map[uuid.UUID]struct{}{}
		patches := []models.UpdateTaskIn{}
		for _, change := range in.Changes {
			if _, exists := seen[change.ID]; exists {
				return apperr.ErrValidation()
			}
			seen[change.ID] = struct{}{}
			task, err := u.GetTask(ctx, scope, change.ID)
			if err != nil {
				return err
			}
			patch, err := domain.PlanningUpdate(task, change)
			if err != nil {
				return err
			}
			next, err := domain.ApplyTaskUpdate(task, &patch)
			if err != nil {
				return err
			}
			if err := domain.ValidateRecurrenceDateUpdate(task, next, false); err != nil {
				return err
			}
			if err := u.validateTask(ctx, scope, next); err != nil {
				return err
			}
			result.Before = append(result.Before, task)
			result.After = append(result.After, next)
			patches = append(patches, patch)
		}
		tasks, err := u.dependencies.Tasks.GetTasks(ctx, models.GetTasksFilters{Scope: scope})
		if err != nil {
			return err
		}
		byID := map[uuid.UUID]models.Task{}
		for _, task := range tasks {
			if task.ParentID != nil {
				if _, isChanged := seen[*task.ParentID]; isChanged {
					return apperr.ErrConflict()
				}
			}
			byID[task.ID] = task
		}
		for _, task := range result.After {
			byID[task.ID] = task
		}
		proposed := make([]models.Task, 0, len(byID))
		for _, task := range byID {
			proposed = append(proposed, task)
		}
		if err := domain.ValidatePlanningOverlaps(proposed, in.Changes, in.AllowOverlap); err != nil {
			return err
		}
		blocks, err := u.GetCalendarBlocks(ctx, scope)
		if err != nil {
			return err
		}
		if err := domain.ValidatePlanningBlocks(result.After, blocks.Items); err != nil {
			return err
		}
		if in.Preview {
			return nil
		}
		result.After = []models.Task{}
		for _, patch := range patches {
			task, err := u.UpdateTask(ctx, scope, &patch)
			if err != nil {
				return err
			}
			result.After = append(result.After, task)
		}
		result.Applied = true
		return nil
	})
	if err != nil {
		return models.PlanningResult{}, err
	}
	return result, nil
}
