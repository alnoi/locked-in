package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) GetCalendarBlocks(ctx context.Context, scope *uuid.UUID) (models.GetCalendarBlocksOut, error) {
	values, err := u.dependencies.CalendarBlocks.GetCalendarBlocks(ctx, models.CalendarBlockFilters{Scope: scope})
	if err != nil {
		return models.GetCalendarBlocksOut{}, err
	}
	return models.GetCalendarBlocksOut{Items: values, Total: len(values)}, nil
}
func (u *UseCase) CreateCalendarBlock(ctx context.Context, scope *uuid.UUID, in models.CreateCalendarBlockIn) (models.CalendarBlock, error) {
	var result models.CalendarBlock
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		if err := models.ValidateCalendarBlock(in.CalendarBlockInput); err != nil {
			return err
		}
		if in.ID != nil {
			if *in.ID == uuid.Nil {
				return apperr.ErrValidation()
			}
			values, err := u.dependencies.CalendarBlocks.GetCalendarBlocks(ctx, models.CalendarBlockFilters{Scope: scope, ID: in.ID})
			if err != nil {
				return err
			}
			if len(values) > 0 {
				result = values[0]
				return nil
			}
		}
		in.OwnerID = *scope
		var err error
		result, err = u.dependencies.CalendarBlocks.CreateCalendarBlock(ctx, in)
		return err
	})
	return result, err
}
func (u *UseCase) UpdateCalendarBlock(ctx context.Context, scope *uuid.UUID, in models.UpdateCalendarBlockIn) (models.CalendarBlock, error) {
	var result models.CalendarBlock
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		if err := models.ValidateCalendarBlock(in.CalendarBlockInput); err != nil {
			return err
		}
		var err error
		result, err = u.dependencies.CalendarBlocks.UpdateCalendarBlock(ctx, scope, in)
		return err
	})
	return result, err
}
func (u *UseCase) DeleteCalendarBlock(ctx context.Context, scope *uuid.UUID, id uuid.UUID) error {
	return u.mutate(ctx, scope, func(ctx context.Context) error {
		return u.dependencies.CalendarBlocks.DeleteCalendarBlock(ctx, scope, id)
	})
}
func (u *UseCase) RestoreCalendarBlock(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.CalendarBlock, error) {
	var result models.CalendarBlock
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		var err error
		result, err = u.dependencies.CalendarBlocks.RestoreCalendarBlock(ctx, scope, id)
		return err
	})
	return result, err
}
