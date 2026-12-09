package usecase

import (
	"context"
	"strconv"
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) refreshRecurrences(ctx context.Context, scope *uuid.UUID) error {
	if u.dependencies.Recurrences == nil {
		return nil
	}
	return u.mutate(ctx, scope, func(ctx context.Context) error {
		values, err := u.dependencies.Recurrences.GetSeries(ctx, models.SeriesFilters{Scope: scope, ActiveOnly: true})
		if err != nil {
			return err
		}
		budget := 1000
		for _, value := range values {
			if budget <= 0 {
				break
			}
			created, err := u.generateSeries(ctx, scope, &value, budget)
			if err != nil {
				return err
			}
			budget -= created
		}
		return nil
	})
}
func (u *UseCase) generateSeries(ctx context.Context, scope *uuid.UUID, series *models.TaskSeries, budget int) (int, error) {
	if !series.Active {
		return 0, nil
	}
	if series.Template.ParentID != nil {
		parents, err := u.dependencies.Tasks.GetTasks(ctx, models.GetTasksFilters{Scope: scope, ID: series.Template.ParentID})
		if err != nil {
			return 0, err
		}
		if len(parents) == 0 || parents[0].Completed {
			return 0, nil
		}
	}
	if series.Template.ListID != nil {
		if _, err := u.GetList(ctx, scope, *series.Template.ListID); err != nil {
			series.Template.ListID = nil
		}
	}
	if series.Rule.Mode == "completion" {
		values, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, SeriesID: &series.ID})
		if err != nil {
			return 0, err
		}
		for _, value := range values {
			if value.Index == series.Cursor-1 && (value.Deleted || value.Completed || value.Skipped) {
				when := value.UpdatedAt
				if value.CompletedAt != nil {
					when = *value.CompletedAt
				}
				previous := series.Cursor
				err := u.advanceCompletionSeries(ctx, scope, series, value, when)
				return series.Cursor - previous, err
			}
		}
		return 0, nil
	}
	location, _ := time.LoadLocation(series.Rule.TimeZone)
	horizon := time.Now().In(location).AddDate(0, 0, 400).Format("2006-01-02")
	created := 0
	for created < budget {
		date := domain.RecurrenceDate(series.Rule, series.Cursor)
		if !domain.RecurrenceAllows(series.Rule, series.Cursor, date) {
			break
		}
		if date > horizon {
			break
		}
		if series.Template.ParentID != nil {
			parent, err := u.GetTask(ctx, scope, *series.Template.ParentID)
			if err != nil {
				return created, err
			}
			limit := parent.DeadlineDate
			if parent.DeadlineAt != nil {
				day := parent.DeadlineAt.In(location).Format("2006-01-02")
				limit = &day
			}
			if limit != nil && date > *limit {
				break
			}
		}
		if err := u.createOccurrence(ctx, scope, *series, series.Cursor, date); err != nil {
			return created, err
		}
		series.Cursor++
		created++
	}
	if created == 0 {
		return 0, nil
	}
	return created, u.dependencies.Recurrences.PutSeries(ctx, scope, *series)
}
func (u *UseCase) createOccurrence(ctx context.Context, scope *uuid.UUID, series models.TaskSeries, index int, date string) error {
	in := domain.RecurrenceTask(series.Template, series.Rule, date)
	id := uuid.NewSHA1(series.ID, []byte(strconv.Itoa(index)))
	in.ID = &id
	in.OwnerID = *scope
	existing, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, SeriesID: &series.ID, Index: &index})
	if err != nil {
		return err
	}
	for _, value := range existing {
		if value.Index == index {
			if !value.Deleted {
				return nil
			}
			if err := u.dependencies.Tasks.RestoreTask(ctx, scope, value.TaskID); err != nil {
				return err
			}
			patch := recurrenceTaskPatch(in)
			patch.ID = value.TaskID
			if _, err := u.dependencies.Tasks.UpdateTask(ctx, scope, &patch); err != nil {
				return err
			}
			value.Date = date
			value.Skipped = false
			value.CompletedAt = nil
			value.Exception = false
			return u.dependencies.Recurrences.PutOccurrence(ctx, scope, value)
		}
	}
	var inherited []uuid.UUID
	if in.ParentID != nil {
		parent, err := u.GetTask(ctx, scope, *in.ParentID)
		if err != nil {
			return err
		}
		inherited = parent.TagIDs
	}
	value := models.Task{Title: in.Title, Description: in.Description, ListID: in.ListID, ParentID: in.ParentID, DeadlineDate: in.DeadlineDate, DeadlineAt: in.DeadlineAt, PlannedDate: in.PlannedDate, PlannedAt: in.PlannedAt, DurationMinutes: in.DurationMinutes, ReminderMode: in.ReminderMode, ReminderMinutesBefore: in.ReminderMinutesBefore, OwnTagIDs: in.TagIDs, TagIDs: domain.InheritProjectTags(in.TagIDs, inherited)}
	if in.ParentID != nil {
		parent, err := u.GetTask(ctx, scope, *in.ParentID)
		if err != nil {
			return err
		}
		if parent.DeadlineTimeZone == "" {
			parent.DeadlineTimeZone = series.Rule.TimeZone
		}
		constrained, err := domain.ConstrainProjectDeadline(value, parent)
		if err != nil {
			return err
		}
		value = constrained
		in.DeadlineDate, in.DeadlineAt, in.ReminderMode = value.DeadlineDate, value.DeadlineAt, value.ReminderMode
	}
	if err := u.validateTask(ctx, scope, value); err != nil {
		return err
	}
	task, err := u.dependencies.Tasks.CreateTask(ctx, &in)
	if err != nil {
		return err
	}
	if err := u.dependencies.Links.SetTaskTags(ctx, &models.SetTagsIn{OwnerID: *scope, ID: task.ID, TagIDs: in.TagIDs}); err != nil {
		return err
	}
	return u.dependencies.Recurrences.PutOccurrence(ctx, scope, models.TaskOccurrence{OwnerID: *scope, TaskID: task.ID, SeriesID: series.ID, Index: index, Date: date})
}
func recurrenceTaskPatch(in models.CreateTaskIn) models.UpdateTaskIn {
	return models.UpdateTaskIn{Title: &in.Title, Description: in.Description, ClearDescription: in.Description == nil, ListID: in.ListID, ClearListID: in.ListID == nil, ParentID: in.ParentID, ClearParentID: in.ParentID == nil, DeadlineDate: in.DeadlineDate, ClearDeadlineDate: in.DeadlineDate == nil, DeadlineAt: in.DeadlineAt, ClearDeadlineAt: in.DeadlineAt == nil, PlannedDate: in.PlannedDate, PlannedAt: in.PlannedAt, ClearPlannedDate: in.PlannedDate == nil, ClearPlannedAt: in.PlannedAt == nil, DurationMinutes: in.DurationMinutes, ClearDurationMinutes: in.DurationMinutes == nil, ReminderMode: &in.ReminderMode, ReminderMinutesBefore: &in.ReminderMinutesBefore, OwnTagIDs: in.OwnTagIDs}
}
func (u *UseCase) advanceCompletionSeries(ctx context.Context, scope *uuid.UUID, series *models.TaskSeries, occ models.TaskOccurrence, completed time.Time) error {
	if !series.Active || series.Rule.Mode != "completion" || series.Cursor != occ.Index+1 {
		return nil
	}
	date := domain.CompletionRecurrenceDate(series.Rule, completed)
	if !domain.RecurrenceAllows(series.Rule, series.Cursor, date) {
		return nil
	}
	if series.Template.ParentID != nil {
		parent, err := u.GetTask(ctx, scope, *series.Template.ParentID)
		if err != nil {
			return err
		}
		location, _ := time.LoadLocation(series.Rule.TimeZone)
		limit := parent.DeadlineDate
		if parent.DeadlineAt != nil {
			day := parent.DeadlineAt.In(location).Format("2006-01-02")
			limit = &day
		}
		if parent.Completed || (limit != nil && date > *limit) {
			return nil
		}
	}
	if err := u.createOccurrence(ctx, scope, *series, series.Cursor, date); err != nil {
		return err
	}
	series.Cursor++
	return u.dependencies.Recurrences.PutSeries(ctx, scope, *series)
}
func (u *UseCase) recurrenceCompletion(ctx context.Context, scope *uuid.UUID, task models.Task, wasCompleted bool, completedAt *time.Time) error {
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
	occurrences, err := u.dependencies.Recurrences.GetOccurrences(ctx, models.OccurrenceFilters{Scope: scope, SeriesID: &series.ID})
	if err != nil {
		return err
	}
	for _, occ := range occurrences {
		if occ.TaskID == task.ID && task.Completed && !wasCompleted {
			when := task.UpdatedAt
			if completedAt != nil {
				when = *completedAt
			}
			occ.CompletedAt = &when
			occ.Skipped = false
			if err := u.dependencies.Recurrences.PutOccurrence(ctx, scope, occ); err != nil {
				return err
			}
			return u.advanceCompletionSeries(ctx, scope, &series, occ, when)
		}
	}
	if !task.Completed && wasCompleted {
		for _, occ := range occurrences {
			if occ.TaskID == task.ID {
				occ.CompletedAt = nil
				if err := u.dependencies.Recurrences.PutOccurrence(ctx, scope, occ); err != nil {
					return err
				}
			}
		}
	}
	if !task.Completed && wasCompleted && series.Rule.Mode == "completion" && series.Cursor == task.Recurrence.Index+2 {
		for _, next := range occurrences {
			if next.Index == task.Recurrence.Index+1 && !next.Completed && !next.Exception {
				if !next.Deleted {
					if _, err := u.dependencies.Tasks.SoftDeleteTask(ctx, models.DeleteTaskFilters{Scope: scope, ID: &next.TaskID}); err != nil {
						return err
					}
				}
				series.Cursor--
				series.Active = true
				return u.dependencies.Recurrences.PutSeries(ctx, scope, series)
			}
		}
	}
	return nil
}
