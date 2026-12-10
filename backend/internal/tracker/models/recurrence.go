package models

import (
	"time"

	"github.com/google/uuid"
)

type RecurrenceRule struct {
	ID        uuid.UUID `json:"id"`
	Mode      string    `json:"mode"`
	Frequency string    `json:"frequency"`
	Interval  int       `json:"interval"`
	Weekdays  []int     `json:"weekdays,omitempty"`
	StartDate string    `json:"startDate"`
	TimeZone  string    `json:"timeZone"`
	EndDate   *string   `json:"endDate,omitempty"`
	Count     *int      `json:"count,omitempty"`
}
type TaskRecurrence struct {
	CompletedAt *time.Time     `json:"completedAt,omitempty"`
	SeriesID    uuid.UUID      `json:"seriesID"`
	Rule        RecurrenceRule `json:"rule"`
	Date        string         `json:"date"`
	Index       int            `json:"index"`
	Skipped     bool           `json:"skipped"`
	Exception   bool           `json:"exception"`
	Active      bool           `json:"active"`
	Template    *Task          `json:"template,omitempty"`
}
type TaskSeries struct {
	RootTaskID uuid.UUID
	ID         uuid.UUID
	OwnerID    uuid.UUID
	Rule       RecurrenceRule
	Template   Task
	Cursor     int
	Active     bool
	UpdatedAt  time.Time
}
type TaskOccurrence struct {
	RemovedBySeries bool
	CompletedAt     *time.Time
	UpdatedAt       time.Time
	OwnerID         uuid.UUID
	TaskID          uuid.UUID
	SeriesID        uuid.UUID
	Index           int
	Date            string
	Skipped         bool
	Exception       bool
	Deleted         bool
	Completed       bool
}
type SeriesFilters struct {
	Scope      *uuid.UUID
	ID         *uuid.UUID
	ActiveOnly bool
}
type OccurrenceFilters struct {
	Index    *int
	Scope    *uuid.UUID
	SeriesID *uuid.UUID
	TaskIDs  []uuid.UUID
}
