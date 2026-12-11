package domain

import (
	"sort"
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func PlanningUpdate(task models.Task, change models.PlanningChange) (models.UpdateTaskIn, error) {
	in := models.UpdateTaskIn{ID: change.ID}
	if task.IsProject || task.Completed {
		return in, apperr.ErrConflict()
	}
	if change.ExpectedUpdatedAt.IsZero() || !task.UpdatedAt.Equal(change.ExpectedUpdatedAt) {
		return in, apperr.ErrConflict()
	}
	if change.ClearPlanning {
		if change.PlannedAt != nil || change.PlannedDate != nil {
			return in, apperr.ErrValidation()
		}
		in.ClearPlannedAt = true
		in.ClearPlannedDate = true
	} else {
		if (change.PlannedAt == nil) == (change.PlannedDate == nil) {
			return in, apperr.ErrValidation()
		}
		if change.PlannedAt != nil && (change.DurationMinutes == nil || *change.DurationMinutes < 1 || *change.DurationMinutes > 1440) {
			return in, apperr.ErrValidation()
		}
		in.PlannedAt = change.PlannedAt
		in.PlannedDate = change.PlannedDate
		in.ClearPlannedDate = change.PlannedAt != nil
		in.ClearPlannedAt = change.PlannedDate != nil
	}
	in.DurationMinutes = change.DurationMinutes
	in.ClearDurationMinutes = change.ClearDuration
	if in.ClearDurationMinutes && in.DurationMinutes != nil {
		return in, apperr.ErrValidation()
	}
	return in, nil
}
func ValidatePlanningOverlaps(tasks []models.Task, changes []models.PlanningChange, allowOverlap bool) error {
	changed := map[uuid.UUID]struct{}{}
	for _, c := range changes {
		changed[c.ID] = struct{}{}
	}
	maximum := 1
	if allowOverlap {
		maximum = 2
	}
	for _, task := range tasks {
		if _, ok := changed[task.ID]; !ok || task.PlannedAt == nil || task.Completed || task.IsProject {
			continue
		}
		end := planningEnd(task)
		type event struct {
			at    time.Time
			delta int
		}
		events := []event{}
		for _, other := range tasks {
			if other.Completed || other.IsProject || other.PlannedAt == nil || (other.Recurrence != nil && other.Recurrence.Skipped) {
				continue
			}
			otherEnd := planningEnd(other)
			if !other.PlannedAt.Before(end) || !otherEnd.After(*task.PlannedAt) {
				continue
			}
			events = append(events, event{*other.PlannedAt, 1}, event{otherEnd, -1})
		}
		sort.Slice(events, func(i, j int) bool {
			if events[i].at.Equal(events[j].at) {
				return events[i].delta < events[j].delta
			}
			return events[i].at.Before(events[j].at)
		})
		count := 0
		for _, e := range events {
			count += e.delta
			if count > maximum {
				return apperr.ErrConflict()
			}
		}
	}
	return nil
}
func planningEnd(task models.Task) time.Time {
	duration := 60
	if task.DurationMinutes != nil {
		duration = *task.DurationMinutes
	}
	return task.PlannedAt.Add(time.Duration(duration) * time.Minute)
}
