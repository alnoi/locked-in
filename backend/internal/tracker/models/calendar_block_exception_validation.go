package models

import (
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
)

func ValidateCalendarBlockException(value CalendarBlockException) error {
	if err := ValidateCalendarBlockExceptionDate(value.OccurrenceDate); err != nil {
		return err
	}
	if value.StartsAt.IsZero() || value.DurationMinutes < 1 || value.DurationMinutes > 1440 || value.StartsAt.Year() < 1 || value.StartsAt.Year() > 9999 {
		return apperr.ErrValidation()
	}
	return nil
}
func ValidateCalendarBlockExceptionDate(date string) error {
	parsed, err := time.Parse(time.DateOnly, date)
	if err != nil || parsed.Year() < 1 || parsed.Year() > 9999 {
		return apperr.ErrValidation()
	}
	return nil
}
