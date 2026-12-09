package calendar_block

import (
	"time"

	"github.com/google/uuid"
)

type entity struct {
	ID              uuid.UUID `db:"id"`
	OwnerID         uuid.UUID `db:"owner_id"`
	Title           string    `db:"title"`
	Kind            string    `db:"kind"`
	StartsAt        time.Time `db:"starts_at"`
	DurationMinutes int       `db:"duration_minutes"`
	Weekdays        []int     `db:"weekdays"`
	TimeZone        string    `db:"time_zone"`
	CreatedAt       time.Time `db:"created_at"`
	UpdatedAt       time.Time `db:"updated_at"`
}
