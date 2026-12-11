package models

import (
	"time"

	"github.com/google/uuid"
)

type CreateTaskIn struct {
	Recurrence            *RecurrenceRule
	IsProject             bool
	ID                    *uuid.UUID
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
	OwnTagIDs             *[]uuid.UUID
	TagIDs                []uuid.UUID
}
type UpdateTaskIn struct {
	ExpectedUpdatedAt     *time.Time
	Recurrence            *RecurrenceRule
	RecurrenceScope       string
	ClearRecurrence       bool
	InheritProjectTags    *bool
	IsProject             *bool
	ID                    uuid.UUID
	Title                 *string
	Description           *string
	ListID                *uuid.UUID
	ParentID              *uuid.UUID
	DeadlineDate          *string
	DeadlineAt            *time.Time
	PlannedDate           *string
	PlannedAt             *time.Time
	DurationMinutes       *int
	ReminderMode          *ReminderMode
	ReminderMinutesBefore *int
	OwnTagIDs             *[]uuid.UUID
	TagIDs                *[]uuid.UUID
	ClearDescription      bool
	ClearListID           bool
	ClearParentID         bool
	ClearDeadlineDate     bool
	ClearDeadlineAt       bool
	ClearPlannedDate      bool
	ClearPlannedAt        bool
	ClearDurationMinutes  bool
}
type GetTasksFilters struct {
	BoardID       *uuid.UUID
	SortBy        *string
	SortDesc      *int
	CreatedAtFrom *time.Time
	CreatedAtTo   *time.Time
	MatchNone     bool
	ID            *uuid.UUID
	Scope         *uuid.UUID
	ListID        *uuid.UUID
	ParentID      *uuid.UUID
	Completed     *bool
	TagIDs        []uuid.UUID
	PlannedFrom   *time.Time
	PlannedTo     *time.Time
	Limit         *int
	Offset        *int
}
type DeleteTaskFilters struct {
	ID    *uuid.UUID
	Scope *uuid.UUID
}
