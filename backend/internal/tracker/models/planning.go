package models

import (
	"time"

	"github.com/google/uuid"
)

type PlanningChange struct {
	ID                uuid.UUID
	ExpectedUpdatedAt time.Time
	PlannedAt         *time.Time
	PlannedDate       *string
	DurationMinutes   *int
	ClearPlanning     bool
	ClearDuration     bool
}
type ApplyPlanningIn struct {
	Changes      []PlanningChange
	Preview      bool
	AllowOverlap bool
}
type PlanningResult struct {
	Before  []Task
	After   []Task
	Applied bool
}
