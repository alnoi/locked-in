package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) getCalendarBlock(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.CalendarBlock, error) {
	values, err := u.dependencies.CalendarBlocks.GetCalendarBlocks(ctx, models.CalendarBlockFilters{Scope: scope, ID: &id})
	if err != nil {
		return models.CalendarBlock{}, err
	}
	if len(values) == 0 {
		return models.CalendarBlock{}, apperr.ErrNotFound()
	}
	return values[0], nil
}
func (u *UseCase) SetCalendarBlockException(ctx context.Context, scope *uuid.UUID, in models.CalendarBlockExceptionInput) (models.CalendarBlock, error) {
	var result models.CalendarBlock
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		block, err := u.getCalendarBlock(ctx, scope, in.ID)
		if err != nil {
			return err
		}
		if err := models.ValidateCalendarBlockException(in.CalendarBlockException); err != nil {
			return err
		}
		if err := domain.ValidateCalendarBlockOccurrence(block, in.OccurrenceDate); err != nil {
			return err
		}
		if err := u.dependencies.CalendarBlocks.SetCalendarBlockException(ctx, scope, in); err != nil {
			return err
		}
		result, err = u.getCalendarBlock(ctx, scope, in.ID)
		return err
	})
	return result, err
}
func (u *UseCase) DeleteCalendarBlockException(ctx context.Context, scope *uuid.UUID, in models.CalendarBlockExceptionFilters) (models.CalendarBlock, error) {
	var result models.CalendarBlock
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		if _, err := u.getCalendarBlock(ctx, scope, in.ID); err != nil {
			return err
		}
		if err := models.ValidateCalendarBlockExceptionDate(in.OccurrenceDate); err != nil {
			return err
		}
		if err := u.dependencies.CalendarBlocks.DeleteCalendarBlockException(ctx, scope, in); err != nil {
			return err
		}
		var err error
		result, err = u.getCalendarBlock(ctx, scope, in.ID)
		return err
	})
	return result, err
}
