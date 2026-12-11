package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) GetTasks(ctx context.Context, scope *uuid.UUID, filters models.GetTasksFilters) (models.GetTasksOut, error) {
	filters.Scope = scope
	if err := u.refreshRecurrences(ctx, scope); err != nil {
		return models.GetTasksOut{}, err
	}
	if filters.ListID != nil {
		if _, err := u.GetList(ctx, scope, *filters.ListID); err != nil {
			return models.GetTasksOut{}, err
		}
	}
	if filters.BoardID != nil {
		selection, err := u.boardSelection(ctx, scope, *filters.BoardID)
		if err != nil {
			return models.GetTasksOut{}, err
		}
		filters.BoardID = selection.RootID
		filters.TagIDs = append(filters.TagIDs, selection.TagIDs...)
		filters.MatchNone = selection.MatchNone
		if filters.Completed != nil && selection.Completed != nil && *filters.Completed != *selection.Completed {
			filters.MatchNone = true
		}
		if selection.Completed != nil {
			filters.Completed = selection.Completed
		}
	}

	items, err := u.dependencies.Tasks.GetTasks(ctx, filters)
	if err != nil {
		return models.GetTasksOut{}, err
	}
	total, err := u.dependencies.Tasks.GetTasksCount(ctx, filters)
	if err != nil {
		return models.GetTasksOut{}, err
	}
	items, err = u.decorateRecurrences(ctx, scope, items)
	if err != nil {
		return models.GetTasksOut{}, err
	}
	return models.GetTasksOut{Items: items, Total: total}, nil
}
func (u *UseCase) GetTask(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.Task, error) {
	values, err := u.dependencies.Tasks.GetTasks(ctx, models.GetTasksFilters{ID: &id, Scope: scope})
	if err != nil {
		return models.Task{}, err
	}
	if len(values) == 0 {
		return models.Task{}, apperr.ErrNotFound()
	}
	values, err = u.decorateRecurrences(ctx, scope, values)
	if err != nil {
		return models.Task{}, err
	}
	return values[0], nil
}
func (u *UseCase) CreateTask(ctx context.Context, scope *uuid.UUID, in *models.CreateTaskIn) (models.Task, error) {
	var result models.Task
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		in.OwnerID = *scope
		if in.ID != nil {
			existing, err := u.dependencies.Tasks.GetTasks(ctx, models.GetTasksFilters{ID: in.ID, Scope: scope})
			if err != nil {
				return err
			}
			if len(existing) > 0 {
				result, err = u.GetTask(ctx, scope, existing[0].ID)
				return err
			}
		}
		var parent models.Task
		if in.ParentID != nil {
			var err error
			parent, err = u.GetTask(ctx, scope, *in.ParentID)
			if err != nil {
				return err
			}
			if err := models.ValidateTaskEditable(parent); err != nil {
				return err
			}
		}
		in.TagIDs = domain.ResolveOwnTaskTags(models.TaskTagSelection{
			RequestedTagIDs: &in.TagIDs, OwnTagIDs: in.OwnTagIDs, ParentTagIDs: parent.TagIDs,
		})
		value := models.Task{IsProject: in.IsProject, Title: in.Title, Description: in.Description, ListID: in.ListID, ParentID: in.ParentID, DeadlineDate: in.DeadlineDate, DeadlineAt: in.DeadlineAt, PlannedDate: in.PlannedDate, PlannedAt: in.PlannedAt, DurationMinutes: in.DurationMinutes, ReminderMode: in.ReminderMode, ReminderMinutesBefore: in.ReminderMinutesBefore, OwnTagIDs: in.TagIDs, TagIDs: domain.InheritProjectTags(in.TagIDs, parent.TagIDs)}
		value, err := domain.ConstrainProjectDeadline(value, parent)
		if err != nil {
			return err
		}
		in.DeadlineDate, in.DeadlineAt, in.ReminderMode = value.DeadlineDate, value.DeadlineAt, value.ReminderMode
		if err := u.validateTask(ctx, scope, value); err != nil {
			return err
		}
		created, err := u.dependencies.Tasks.CreateTask(ctx, in)
		if err != nil {
			return err
		}
		if err := u.dependencies.Links.SetTaskTags(ctx, &models.SetTagsIn{OwnerID: *scope, ID: created.ID, TagIDs: in.TagIDs}); err != nil {
			return err
		}
		created.OwnTagIDs = in.TagIDs
		created.TagIDs = value.TagIDs
		result = created
		if in.Recurrence != nil {
			result, err = u.configureRecurrence(ctx, scope, created, in.Recurrence, false)
			return err
		}
		return nil
	})
	return result, err
}
func (u *UseCase) UpdateTask(ctx context.Context, scope *uuid.UUID, in *models.UpdateTaskIn) (models.Task, error) {
	var result models.Task
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		current, err := u.GetTask(ctx, scope, in.ID)
		if err != nil {
			return err
		}
		if in.ExpectedUpdatedAt != nil && !current.UpdatedAt.Equal(*in.ExpectedUpdatedAt) {
			return apperr.ErrConflict()
		}
		if err := models.ValidateTaskEditable(current); err != nil {
			return err
		}
		value, err := domain.ApplyTaskUpdate(current, in)
		if err != nil {
			return err
		}
		if err := domain.ValidateRecurrenceDateUpdate(current, value, in.ClearRecurrence); err != nil {
			return err
		}
		var parent models.Task
		if value.ParentID != nil {
			parent, err = u.GetTask(ctx, scope, *value.ParentID)
			if err != nil {
				return err
			}
			if current.ParentID == nil || *current.ParentID != parent.ID {
				if err := models.ValidateTaskEditable(parent); err != nil {
					return err
				}
			}
		}
		value.OwnTagIDs = domain.ResolveOwnTaskTags(models.TaskTagSelection{
			CurrentOwnTagIDs: current.OwnTagIDs, CurrentInheritedTagIDs: current.TagIDs,
			ParentTagIDs: parent.TagIDs, RequestedTagIDs: in.TagIDs, OwnTagIDs: in.OwnTagIDs,
		})
		value.TagIDs = domain.InheritProjectTags(value.OwnTagIDs, parent.TagIDs)
		constrained, err := domain.ConstrainProjectDeadline(value, parent)
		if err != nil {
			return err
		}
		if patch := domain.ProjectDeadlineUpdate(value, constrained); patch != nil {
			in.DeadlineDate, in.DeadlineAt = patch.DeadlineDate, patch.DeadlineAt
			in.ClearDeadlineDate, in.ClearDeadlineAt = patch.ClearDeadlineDate, patch.ClearDeadlineAt
			in.ReminderMode = patch.ReminderMode
		}
		value = constrained
		if err := u.validateTask(ctx, scope, value); err != nil {
			return err
		}
		updated, err := u.dependencies.Tasks.UpdateTask(ctx, scope, in)
		if err != nil {
			return err
		}
		if in.TagIDs != nil || in.OwnTagIDs != nil {
			if err := u.dependencies.Links.SetTaskTags(ctx, &models.SetTagsIn{OwnerID: *scope, ID: in.ID, TagIDs: value.OwnTagIDs}); err != nil {
				return err
			}
		}
		if err := u.constrainProjectChildren(ctx, scope, updated); err != nil {
			return err
		}
		updated.OwnTagIDs = value.OwnTagIDs
		updated.TagIDs = value.TagIDs
		updated.Recurrence = current.Recurrence
		rule := in.Recurrence
		if in.RecurrenceScope == "future" && rule == nil && current.Recurrence != nil {
			value := current.Recurrence.Rule
			value.ID = uuid.New()
			value.StartDate = current.Recurrence.Date
			if value.Count != nil {
				count := max(1, *value.Count-current.Recurrence.Index)
				value.Count = &count
			}
			rule = &value
		}
		result, err = u.configureRecurrence(ctx, scope, updated, rule, in.ClearRecurrence)
		return err
	})
	return result, err
}
func (u *UseCase) DeleteTask(ctx context.Context, scope *uuid.UUID, id uuid.UUID) error {
	return u.mutate(ctx, scope, func(ctx context.Context) error {
		if err := u.markOccurrenceException(ctx, scope, id); err != nil {
			return err
		}
		count, err := u.dependencies.Tasks.GetTasksCount(ctx, models.GetTasksFilters{Scope: scope, ParentID: &id})
		if err != nil {
			return err
		}
		if count > 0 {
			return apperr.ErrConflict()
		}
		affected, err := u.dependencies.Tasks.SoftDeleteTask(ctx, models.DeleteTaskFilters{ID: &id, Scope: scope})
		if err != nil {
			return err
		}
		if affected == 0 {
			return apperr.ErrNotFound()
		}
		return nil
	})
}
func (u *UseCase) validateTask(ctx context.Context, scope *uuid.UUID, value models.Task) error {
	if value.IsProject && value.Recurrence != nil {
		return apperr.ErrValidation()
	}
	if err := models.ValidateTask(value); err != nil {
		return err
	}
	if err := u.validateTags(ctx, scope, value.TagIDs); err != nil {
		return err
	}
	if value.ListID != nil {
		list, err := u.GetList(ctx, scope, *value.ListID)
		if err != nil {
			return err
		}
		_ = list
	}
	if value.ParentID == nil {
		return nil
	}
	parent, err := u.GetTask(ctx, scope, *value.ParentID)
	if err != nil {
		return err
	}
	related := []models.Task{parent}
	if value.ID != uuid.Nil {
		limit := 1
		children, err := u.dependencies.Tasks.GetTasks(ctx, models.GetTasksFilters{Scope: scope, ParentID: &value.ID, Limit: &limit})
		if err != nil {
			return err
		}
		related = append(related, children...)
	}
	return domain.ValidateTaskHierarchy(value, related)
}
func (u *UseCase) SetTaskCompleted(ctx context.Context, scope *uuid.UUID, in *models.SetTaskCompletedIn) (models.Task, error) {
	var result models.Task
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		previous, err := u.GetTask(ctx, scope, in.ID)
		if err != nil {
			return err
		}
		if _, err = u.dependencies.Tasks.SetTaskCompleted(ctx, scope, in); err != nil {
			return err
		}
		result, err = u.GetTask(ctx, scope, in.ID)
		if err != nil {
			return err
		}
		if err = u.recurrenceCompletion(ctx, scope, result, previous.Completed, result.CompletedAt); err != nil {
			return err
		}
		result, err = u.GetTask(ctx, scope, in.ID)
		return err
	})
	return result, err
}

func (u *UseCase) RestoreTask(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.Task, error) {
	var result models.Task
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		live, err := u.dependencies.Tasks.GetTasks(ctx, models.GetTasksFilters{Scope: scope, ID: &id})
		if err != nil {
			return err
		}
		if len(live) > 0 {
			result, err = u.GetTask(ctx, scope, id)
			return err
		}
		if err := u.dependencies.Tasks.RestoreTask(ctx, scope, id); err != nil {
			return err
		}
		value, err := u.GetTask(ctx, scope, id)
		if err != nil {
			return err
		}
		if err := u.validateTask(ctx, scope, value); err != nil {
			return err
		}
		if value.Completed {
			result = value
			return nil
		}
		if value.ParentID != nil {
			parent, err := u.GetTask(ctx, scope, *value.ParentID)
			if err != nil {
				return err
			}
			constrained, err := domain.ConstrainProjectDeadline(value, parent)
			if err != nil {
				return err
			}
			if patch := domain.ProjectDeadlineUpdate(value, constrained); patch != nil {
				value, err = u.dependencies.Tasks.UpdateTask(ctx, scope, patch)
				if err != nil {
					return err
				}
			}
		}
		if err := u.constrainProjectChildren(ctx, scope, value); err != nil {
			return err
		}
		if !value.Completed {
			if err := u.recurrenceCompletion(ctx, scope, value, true, nil); err != nil {
				return err
			}
		}
		result, err = u.GetTask(ctx, scope, id)
		return err
	})
	return result, err
}
