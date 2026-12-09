package usecase

import (
	"context"
	"time"

	"github.com/alnoi/locked-in/backend/internal/identity/models"
	tracker "github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *AuthorizedUseCase) RecurrenceAction(ctx context.Context, actor models.Actor, id uuid.UUID, action string, completedAt *time.Time) (tracker.Task, error) {
	if err := actor.Require(); err != nil {
		return tracker.Task{}, err
	}
	return u.core.RecurrenceAction(ctx, actor.Scope(), id, action, completedAt)
}
