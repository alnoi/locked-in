package models

import (
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
)

func ValidateCalendarBlock(value CalendarBlockInput) error {
	if err := ValidateName(value.Title); err != nil {
		return err
	}
	if value.Kind != "sleep" && value.Kind != "lunch" && value.Kind != "custom" {
		return apperr.ErrValidation()
	}
	if value.StartsAt.Year() < 1970 || value.StartsAt.Year() > 2200 || value.DurationMinutes < 1 || value.DurationMinutes > 1440 {
		return apperr.ErrValidation()
	}
	if value.TimeZone == "" || value.TimeZone == "Local" {
		return apperr.ErrValidation()
	}
	if _, err := time.LoadLocation(value.TimeZone); err != nil {
		return apperr.ErrValidation()
	}
	seen := map[int]bool{}
	for _, day := range value.Weekdays {
		if day < 1 || day > 7 || seen[day] {
			return apperr.ErrValidation()
		}
		seen[day] = true
	}
	return nil
}
