package usecase

import (
	"context"

	identity "github.com/alnoi/locked-in/backend/internal/identity/models"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func (u *AuthorizedUseCase) SetCalendarBlockException(ctx context.Context, actor identity.Actor, in models.CalendarBlockExceptionInput) (models.CalendarBlock, error) {
	if err := actor.Require(); err != nil {
		return models.CalendarBlock{}, err
	}
	return u.core.SetCalendarBlockException(ctx, actor.Scope(), in)
}
func (u *AuthorizedUseCase) DeleteCalendarBlockException(ctx context.Context, actor identity.Actor, in models.CalendarBlockExceptionFilters) (models.CalendarBlock, error) {
	if err := actor.Require(); err != nil {
		return models.CalendarBlock{}, err
	}
	return u.core.DeleteCalendarBlockException(ctx, actor.Scope(), in)
}
