package models

import (
	"time"

	"github.com/google/uuid"
)

type Task struct {
	Recurrence            *TaskRecurrence
	DeadlineTimeZone      string
	IsProject             bool
	ID                    uuid.UUID
	OwnerID               uuid.UUID
	Title                 string
	Description           *string
	ListID                *uuid.UUID
	ParentID              *uuid.UUID
	DeadlineDate          *string
	DeadlineAt            *time.Time
	PlannedDate           *string
	PlannedAt             *time.Time
	DurationMinutes       *int
	ReminderMode          ReminderMode
	ReminderMinutesBefore int
	Completed             bool
	CompletedAt           *time.Time
	OwnTagIDs             []uuid.UUID
	TagIDs                []uuid.UUID
	CreatedAt             time.Time
	UpdatedAt             time.Time
}
