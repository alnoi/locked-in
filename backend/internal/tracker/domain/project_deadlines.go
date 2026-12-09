package domain

import (
	"time"

	"github.com/AlekSi/pointer"
	"github.com/alnoi/locked-in/backend/internal/app/apperr"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func ConstrainProjectDeadline(value, parent models.Task) (models.Task, error) {
	if value.DeadlineDate != nil && value.DeadlineAt != nil {
		return value, apperr.ErrValidation()
	}
	if parent.DeadlineDate == nil && parent.DeadlineAt == nil {
		return value, nil
	}
	location, err := time.LoadLocation(parent.DeadlineTimeZone)
	if err != nil {
		return value, err
	}
	deadline, err := taskDeadlineBoundary(value, location)
	if err != nil {
		return value, err
	}
	limit, err := taskDeadlineBoundary(parent, location)
	if err != nil {
		return value, err
	}
	later := deadline.After(limit)
	if value.DeadlineAt != nil && parent.DeadlineDate != nil && deadline.Equal(limit) {
		later = true
	}
	if value.DeadlineDate == nil && value.DeadlineAt == nil || later {
		value.DeadlineDate = parent.DeadlineDate
		value.DeadlineAt = parent.DeadlineAt
		if value.ReminderMode == models.ReminderModeAlarm && value.PlannedAt == nil && value.DeadlineAt == nil {
			value.ReminderMode = models.ReminderModeNotification
		}
	}
	return value, nil
}

func taskDeadlineBoundary(value models.Task, location *time.Location) (time.Time, error) {
	if value.DeadlineAt != nil {
		return *value.DeadlineAt, nil
	}
	if value.DeadlineDate == nil {
		return time.Time{}, nil
	}
	date, err := time.ParseInLocation(time.DateOnly, *value.DeadlineDate, location)
	if err != nil {
		return time.Time{}, apperr.ErrValidation()
	}
	return date.AddDate(0, 0, 1), nil
}

func ProjectDeadlineUpdate(current, constrained models.Task) *models.UpdateTaskIn {
	if sameDeadlineDate(current.DeadlineDate, constrained.DeadlineDate) && sameDeadlineAt(current.DeadlineAt, constrained.DeadlineAt) {
		return nil
	}
	return &models.UpdateTaskIn{
		ID: current.ID, DeadlineDate: constrained.DeadlineDate, DeadlineAt: constrained.DeadlineAt,
		ClearDeadlineDate: constrained.DeadlineDate == nil, ClearDeadlineAt: constrained.DeadlineAt == nil,
		ReminderMode: pointer.To(constrained.ReminderMode),
	}
}

func sameDeadlineDate(first, second *string) bool {
	if first == nil || second == nil {
		return first == second
	}
	return *first == *second
}

func sameDeadlineAt(first, second *time.Time) bool {
	if first == nil || second == nil {
		return first == second
	}
	return first.Equal(*second)
}
