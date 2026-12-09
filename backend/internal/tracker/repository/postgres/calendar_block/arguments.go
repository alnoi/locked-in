package calendar_block

import (
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

func arguments(owner, id uuid.UUID, in models.CalendarBlockInput) pgx.NamedArgs {
	weekdays := in.Weekdays
	if weekdays == nil {
		weekdays = []int{}
	}
	return pgx.NamedArgs{"scope": owner, "id": id, "title": in.Title, "kind": in.Kind, "starts_at": in.StartsAt, "duration_minutes": in.DurationMinutes, "weekdays": weekdays, "time_zone": in.TimeZone}
}
