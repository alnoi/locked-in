package usecase

import (
	"context"
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) configureRecurrence(ctx context.Context, scope *uuid.UUID, task models.Task, rule *models.RecurrenceRule, clear bool) (models.Task, error) {
	if clear && rule != nil {
		return task, apperr.ErrValidation()
	}
	if clear {
		if err := u.stopRecurrence(ctx, scope, task, false); err != nil {
			return task, err
		}
		if err := u.dependencies.Recurrences.DetachOccurrence(ctx, scope, task.ID); err != nil {
			return task, err
		}
		return u.GetTask(ctx, scope, task.ID)
	}
	if rule == nil {
		if err := u.markOccurrenceException(ctx, scope, task.ID); err != nil {
			return task, err
		}
		return u.GetTask(ctx, scope, task.ID)
	}
	if err := models.ValidateRecurrence(*rule); err != nil {
		return task, err
	}
	normalized := domain.NormalizeRecurrenceRule(*rule)
	rule = &normalized
	if err := models.ValidateRecurrence(*rule); err != nil {
		return task, err
	}
	children, err := u.dependencies.Tasks.GetTasksCount(ctx, models.GetTasksFilters{Scope: scope, ParentID: &task.ID})
	if err != nil {
		return task, err
	}
	if task.IsProject || task.Completed || children > 0 {
		return task, apperr.ErrValidation()
	}
	if task.Recurrence != nil && task.Recurrence.SeriesID == rule.ID {
		return task, nil
	}
	if err := u.stopRecurrence(ctx, scope, task, false); err != nil {
		return task, err
	}
	location, _ := time.LoadLocation(rule.TimeZone)
	base := rule.StartDate
	if task.Recurrence != nil {
		base = task.Recurrence.Date
	} else if task.PlannedAt != nil {
		base = task.PlannedAt.In(location).Format("2006-01-02")
	} else if task.DeadlineAt != nil {
		base = task.DeadlineAt.In(location).Format("2006-01-02")
	} else if task.DeadlineDate != nil {
		base = *task.DeadlineDate
	}
	if base != rule.StartDate {
		shiftedRule := *rule
		shiftedRule.StartDate = base
		shifted := domain.RecurrenceTask(task, shiftedRule, rule.StartDate)
		patch := recurrenceTaskPatch(shifted)
		patch.ID = task.ID
		if _, err := u.dependencies.Tasks.UpdateTask(ctx, scope, &patch); err != nil {
			return task, err
		}
		var err error
		task, err = u.GetTask(ctx, scope, task.ID)
		if err != nil {
			return task, err
		}
	}
	if task.ParentID != nil {
		parent, err := u.GetTask(ctx, scope, *task.ParentID)
		if err != nil {
			return task, err
		}
		value, err := domain.ConstrainProjectDeadline(task, parent)
		if err != nil {
			return task, err
		}
		if patch := domain.ProjectDeadlineUpdate(task, value); patch != nil {
			if _, err := u.dependencies.Tasks.UpdateTask(ctx, scope, patch); err != nil {
				return task, err
			}
			value.Recurrence = task.Recurrence
			task = value
		}
	}
	template := task
	template.Recurrence = nil
	template.Completed = false
	series := models.TaskSeries{ID: rule.ID, OwnerID: *scope, RootTaskID: task.ID, Rule: *rule, Template: template, Cursor: 1, Active: true}
	if err := u.dependencies.Recurrences.PutSeries(ctx, scope, series); err != nil {
		return task, err
	}
	if err := u.dependencies.Recurrences.PutOccurrence(ctx, scope, models.TaskOccurrence{OwnerID: *scope, TaskID: task.ID, SeriesID: series.ID, Date: rule.StartDate, Index: 0}); err != nil {
		return task, err
	}
	if _, err := u.generateSeries(ctx, scope, &series, 1000); err != nil {
		return task, err
	}
	return u.GetTask(ctx, scope, task.ID)
}
func (u *UseCase) stopRecurrence(ctx context.Context, scope *uuid.UUID, task models.Task, deleteCurrent bool) error {
	if task.Recurrence == nil {
		return nil
	}
	values, err := u.dependencies.Recurrences.GetSeries(ctx, models.SeriesFilters{Scope: scope, ID: &task.Recurrence.SeriesID})
	if err != nil {
		return err
	}
	if len(values) == 0 {
		return apperr.ErrNotFound()
	}
	series := values[0]
	series.Active = false
	if err := u.dependencies.Recurrences.PutSeries(ctx, scope, series); err != nil {
		return err
	}
	occurrences, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, SeriesID: &series.ID})
	if err != nil {
		return err
	}
	for _, occ := range occurrences {
		selected := occ.TaskID == task.ID
		if occ.Index < task.Recurrence.Index || occ.Deleted || (!selected && occ.Completed) || (selected && !deleteCurrent) {
			continue
		}
		occ.RemovedBySeries = true
		if err := u.dependencies.Recurrences.PutOccurrence(ctx, scope, occ); err != nil {
			return err
		}
		if _, err := u.dependencies.Tasks.SoftDeleteTask(ctx, models.DeleteTaskFilters{Scope: scope, ID: &occ.TaskID}); err != nil {
			return err
		}
	}
	return nil
}
func (u *UseCase) RecurrenceAction(ctx context.Context, scope *uuid.UUID, id uuid.UUID, action string, completedAt *time.Time) (models.Task, error) {
	var result models.Task
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		if action == "restoreFuture" {
			var err error
			result, err = u.restoreRecurrenceFuture(ctx, scope, id)
			return err
		}
		task, err := u.GetTask(ctx, scope, id)
		if err != nil {
			return err
		}
		if task.Recurrence == nil {
			return apperr.ErrValidation()
		}
		switch action {
		case "stop":
			if err := u.stopRecurrence(ctx, scope, task, false); err != nil {
				return err
			}
			if err := u.dependencies.Recurrences.DetachOccurrence(ctx, scope, id); err != nil {
				return err
			}
		case "deleteFuture":
			if err := u.stopRecurrence(ctx, scope, task, true); err != nil {
				return err
			}
			result = task
			return nil
		case "skip", "unskip":
			if task.Completed {
				return apperr.ErrConflict()
			}
			values, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, TaskIDs: []uuid.UUID{id}})
			if err != nil {
				return err
			}
			if len(values) != 1 {
				return apperr.ErrNotFound()
			}
			occ := values[0]
			oldSkipped := occ.Skipped
			if action == "skip" {
				when := time.Now()
				if completedAt != nil {
					when = *completedAt
				}
				occ.CompletedAt = &when
			} else {
				occ.CompletedAt = nil
			}
			occ.Skipped = action == "skip"
			occ.Exception = true
			if err := u.dependencies.Recurrences.PutOccurrence(ctx, scope, occ); err != nil {
				return err
			}
			series, err := u.dependencies.Recurrences.GetSeries(ctx, models.SeriesFilters{Scope: scope, ID: &occ.SeriesID})
			if err != nil {
				return err
			}
			if len(series) != 1 {
				return apperr.ErrNotFound()
			}
			if occ.Skipped && !oldSkipped {
				if err := u.advanceCompletionSeries(ctx, scope, &series[0], occ, *occ.CompletedAt); err != nil {
					return err
				}
			}
			if !occ.Skipped && oldSkipped {
				task.Completed = false
				if err := u.recurrenceCompletion(ctx, scope, task, true, nil); err != nil {
					return err
				}
			}
		default:
			return apperr.ErrValidation()
		}
		result, err = u.GetTask(ctx, scope, id)
		return err
	})
	return result, err
}
