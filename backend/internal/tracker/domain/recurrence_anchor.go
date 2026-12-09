package domain

import (
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func RecurrenceAnchorDate(task models.Task, timeZone string) (string, error) {
	location, err := time.LoadLocation(timeZone)
	if err != nil {
		return "", apperr.ErrValidation()
	}
	if task.PlannedAt != nil {
		return task.PlannedAt.In(location).Format(time.DateOnly), nil
	}
	if task.PlannedDate != nil {
		return *task.PlannedDate, nil
	}
	return "", apperr.ErrValidation()
}
func ValidateRecurrenceDateUpdate(current, updated models.Task, clear bool) error {
	if clear || current.Recurrence == nil || !current.Recurrence.Active {
		return nil
	}
	if current.PlannedAt == nil && current.PlannedDate == nil {
		return nil
	}
	if updated.PlannedAt == nil && updated.PlannedDate == nil {
		return apperr.ErrValidation()
	}
	return nil
}
