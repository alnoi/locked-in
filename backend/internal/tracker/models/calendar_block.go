package models

import (
	"time"

	"github.com/google/uuid"
)

type CalendarBlockInput struct {
	Title           string
	Kind            string
	StartsAt        time.Time
	DurationMinutes int
	Weekdays        []int
	TimeZone        string
}
type CalendarBlock struct {
	Exceptions []CalendarBlockException
	CalendarBlockInput
	ID        uuid.UUID
	OwnerID   uuid.UUID
	CreatedAt time.Time
	UpdatedAt time.Time
}
type CreateCalendarBlockIn struct {
	CalendarBlockInput
	ID      *uuid.UUID
	OwnerID uuid.UUID
}
type UpdateCalendarBlockIn struct {
	CalendarBlockInput
	ID uuid.UUID
}
type CalendarBlockFilters struct {
	Scope *uuid.UUID
	ID    *uuid.UUID
}
type GetCalendarBlocksOut struct {
	Items []CalendarBlock
	Total int
}
