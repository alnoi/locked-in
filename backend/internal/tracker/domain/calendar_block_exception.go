package domain

import (
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func ValidateCalendarBlockOccurrence(block models.CalendarBlock, date string) error {
	location, err := time.LoadLocation(block.TimeZone)
	if err != nil {
		return apperr.ErrValidation()
	}
	day, err := time.ParseInLocation(time.DateOnly, date, location)
	if err != nil || len(block.Weekdays) == 0 || date < block.StartsAt.In(location).Format(time.DateOnly) {
		return apperr.ErrValidation()
	}
	weekday := (int(day.Weekday())+6)%7 + 1
	for _, selected := range block.Weekdays {
		if selected == weekday {
			return nil
		}
	}
	return apperr.ErrValidation()
}
