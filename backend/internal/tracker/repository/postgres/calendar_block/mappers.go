package calendar_block

import "github.com/alnoi/locked-in/backend/internal/tracker/models"

func entityToModel(value entity) models.CalendarBlock {
	weekdays := value.Weekdays
	if weekdays == nil {
		weekdays = []int{}
	}
	return models.CalendarBlock{ID: value.ID, OwnerID: value.OwnerID, CreatedAt: value.CreatedAt, UpdatedAt: value.UpdatedAt,
		CalendarBlockInput: models.CalendarBlockInput{Title: value.Title, Kind: value.Kind, StartsAt: value.StartsAt, DurationMinutes: value.DurationMinutes, Weekdays: weekdays, TimeZone: value.TimeZone}}
}
func entitiesToModels(values []entity) []models.CalendarBlock {
	out := make([]models.CalendarBlock, 0, len(values))
	for _, value := range values {
		out = append(out, entityToModel(value))
	}
	return out
}
