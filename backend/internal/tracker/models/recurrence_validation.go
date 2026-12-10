package models

import (
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/google/uuid"
)

func ValidateRecurrence(rule RecurrenceRule) error {
	if rule.ID == uuid.Nil || (rule.Mode != "schedule" && rule.Mode != "completion") || rule.Interval < 1 || rule.Interval > 99 {
		return apperr.ErrValidation()
	}
	if rule.Frequency != "day" && rule.Frequency != "week" && rule.Frequency != "month" && rule.Frequency != "year" {
		return apperr.ErrValidation()
	}
	start, err := time.Parse("2006-01-02", rule.StartDate)
	if err != nil || start.Year() < 1970 || start.Year() > 2200 {
		return apperr.ErrValidation()
	}
	if _, err := time.LoadLocation(rule.TimeZone); err != nil {
		return apperr.ErrValidation()
	}
	if rule.EndDate != nil {
		end, err := time.Parse("2006-01-02", *rule.EndDate)
		if err != nil || end.Before(start) {
			return apperr.ErrValidation()
		}
	}
	if rule.Count != nil && (*rule.Count < 1 || *rule.Count > 10000 || rule.EndDate != nil) {
		return apperr.ErrValidation()
	}
	if len(rule.Weekdays) > 7 {
		return apperr.ErrValidation()
	}
	seen := map[int]bool{}
	for _, day := range rule.Weekdays {
		if day < 1 || day > 7 || seen[day] {
			return apperr.ErrValidation()
		}
		seen[day] = true
	}
	if rule.Frequency == "week" && rule.Mode == "schedule" && len(rule.Weekdays) == 0 {
		return apperr.ErrValidation()
	}
	return nil
}
