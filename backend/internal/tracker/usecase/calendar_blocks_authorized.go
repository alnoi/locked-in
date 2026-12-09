package usecase

import (
	"context"

	identity "github.com/alnoi/locked-in/backend/internal/identity/models"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *AuthorizedUseCase) GetCalendarBlocks(ctx context.Context, actor identity.Actor) (models.GetCalendarBlocksOut, error) {
	if err := actor.Require(); err != nil {
		return models.GetCalendarBlocksOut{}, err
	}
	return u.core.GetCalendarBlocks(ctx, actor.Scope())
}
func (u *AuthorizedUseCase) CreateCalendarBlock(ctx context.Context, actor identity.Actor, in models.CreateCalendarBlockIn) (models.CalendarBlock, error) {
	if err := actor.Require(); err != nil {
		return models.CalendarBlock{}, err
	}
	return u.core.CreateCalendarBlock(ctx, actor.Scope(), in)
}
func (u *AuthorizedUseCase) UpdateCalendarBlock(ctx context.Context, actor identity.Actor, in models.UpdateCalendarBlockIn) (models.CalendarBlock, error) {
	if err := actor.Require(); err != nil {
		return models.CalendarBlock{}, err
	}
	return u.core.UpdateCalendarBlock(ctx, actor.Scope(), in)
}
func (u *AuthorizedUseCase) DeleteCalendarBlock(ctx context.Context, actor identity.Actor, id uuid.UUID) error {
	if err := actor.Require(); err != nil {
		return err
	}
	return u.core.DeleteCalendarBlock(ctx, actor.Scope(), id)
}
func (u *AuthorizedUseCase) RestoreCalendarBlock(ctx context.Context, actor identity.Actor, id uuid.UUID) (models.CalendarBlock, error) {
	if err := actor.Require(); err != nil {
		return models.CalendarBlock{}, err
	}
	return u.core.RestoreCalendarBlock(ctx, actor.Scope(), id)
}
