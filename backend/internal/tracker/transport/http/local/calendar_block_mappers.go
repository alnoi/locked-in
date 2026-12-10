package local

import (
	tracker_genapi "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func mapCalendarBlockInput(value tracker_genapi.CalendarBlockInput) (models.CalendarBlockInput, error) {
	in := models.CalendarBlockInput{Title: value.Title, Kind: string(value.Kind), StartsAt: value.StartsAt, DurationMinutes: value.DurationMinutes, TimeZone: value.TimeZone, Weekdays: []int{}}
	if value.Weekdays != nil {
		in.Weekdays = *value.Weekdays
	}
	return in, models.ValidateCalendarBlock(in)
}
func mapCalendarBlockOut(value models.CalendarBlock) tracker_genapi.CalendarBlockOut {
	weekdays := value.Weekdays
	if weekdays == nil {
		weekdays = []int{}
	}
	exceptions := make([]tracker_genapi.CalendarBlockException, 0, len(value.Exceptions))
	for _, exception := range value.Exceptions {
		exceptions = append(exceptions, tracker_genapi.CalendarBlockException{OccurrenceDate: exception.OccurrenceDate, StartsAt: exception.StartsAt, DurationMinutes: exception.DurationMinutes})
	}
	return tracker_genapi.CalendarBlockOut{Exceptions: exceptions, ID: value.ID, Title: value.Title, Kind: tracker_genapi.CalendarBlockOutKind(value.Kind), StartsAt: value.StartsAt, DurationMinutes: value.DurationMinutes, Weekdays: weekdays, TimeZone: value.TimeZone, CreatedAt: value.CreatedAt, UpdatedAt: value.UpdatedAt}
}
