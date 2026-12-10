package models

import (
	"time"

	"github.com/google/uuid"
)

type SetTaskCompletedIn struct {
	CompletedAt *time.Time
	ID          uuid.UUID
	Completed   bool
}
