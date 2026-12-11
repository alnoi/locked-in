package domain

import (
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func ValidatePlanningBlocks(tasks []models.Task, blocks []models.CalendarBlock) error {
	for _, task := range tasks {
		if task.PlannedAt == nil {
			continue
		}
		start := *task.PlannedAt
		end := planningEnd(task)
		for _, block := range blocks {
			location, err := time.LoadLocation(block.TimeZone)
			if err != nil {
				return apperr.ErrValidation()
			}
			overlaps := func(at time.Time, duration int) bool {
				return at.Before(end) && at.Add(time.Duration(duration)*time.Minute).After(start)
			}
			exceptions := map[string]struct{}{}
			for _, exception := range block.Exceptions {
				exceptions[exception.OccurrenceDate] = struct{}{}
				if overlaps(exception.StartsAt, exception.DurationMinutes) {
					return apperr.ErrConflict()
				}
			}
			if len(block.Weekdays) == 0 {
				if _, changed := exceptions[block.StartsAt.In(location).Format(time.DateOnly)]; !changed && overlaps(block.StartsAt, block.DurationMinutes) {
					return apperr.ErrConflict()
				}
				continue
			}
			local := start.In(location).AddDate(0, 0, -1)
			clock := block.StartsAt.In(location)
			day := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, location)
			for ; day.Before(end); day = day.AddDate(0, 0, 1) {
				weekday := int(day.Weekday())
				if weekday == 0 {
					weekday = 7
				}
				matches := false
				for _, value := range block.Weekdays {
					if value == weekday {
						matches = true
					}
				}
				if _, changed := exceptions[day.Format(time.DateOnly)]; changed || !matches {
					continue
				}
				at := time.Date(day.Year(), day.Month(), day.Day(), clock.Hour(), clock.Minute(), clock.Second(), 0, location)
				if !at.Before(block.StartsAt) && overlaps(at, block.DurationMinutes) {
					return apperr.ErrConflict()
				}
			}
		}
	}
	return nil
}
