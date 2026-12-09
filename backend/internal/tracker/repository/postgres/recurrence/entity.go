package recurrence

import (
	"time"

	"github.com/google/uuid"
)

type seriesEntity struct {
	ID         uuid.UUID `db:"id"`
	OwnerID    uuid.UUID `db:"owner_id"`
	RootTaskID uuid.UUID `db:"root_task_id"`
	Rule       []byte    `db:"rule"`
	Template   []byte    `db:"template"`
	Cursor     int       `db:"cursor"`
	Active     bool      `db:"active"`
	UpdatedAt  time.Time `db:"updated_at"`
}
type occurrenceEntity struct {
	RemovedBySeries bool       `db:"removed_by_series"`
	CompletedAt     *time.Time `db:"completed_at"`
	OwnerID         uuid.UUID  `db:"owner_id"`
	TaskID          uuid.UUID  `db:"task_id"`
	SeriesID        uuid.UUID  `db:"series_id"`
	Index           int        `db:"occurrence_index"`
	Date            time.Time  `db:"occurrence_date"`
	Skipped         bool       `db:"skipped"`
	Exception       bool       `db:"is_exception"`
	Deleted         bool       `db:"deleted"`
	Completed       bool       `db:"completed"`
	UpdatedAt       time.Time  `db:"updated_at"`
}
