package models

import (
	"time"

	"github.com/google/uuid"
)

type CalendarBlockException struct {
	OccurrenceDate  string
	StartsAt        time.Time
	DurationMinutes int
}
type CalendarBlockExceptionInput struct {
	ID uuid.UUID
	CalendarBlockException
}
type CalendarBlockExceptionFilters struct {
	ID             uuid.UUID
	OccurrenceDate string
}
