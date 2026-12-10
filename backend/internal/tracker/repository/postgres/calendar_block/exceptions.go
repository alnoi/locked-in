package calendar_block

import (
	"context"
	"fmt"
	"time"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

func (r *Repository) withExceptions(ctx context.Context, scope *uuid.UUID, blocks []models.CalendarBlock) ([]models.CalendarBlock, error) {
	if len(blocks) == 0 {
		return blocks, nil
	}
	ids := make([]uuid.UUID, 0, len(blocks))
	positions := make(map[uuid.UUID]int, len(blocks))
	for index := range blocks {
		ids = append(ids, blocks[index].ID)
		positions[blocks[index].ID] = index
		blocks[index].Exceptions = []models.CalendarBlockException{}
	}
	rows, err := r.getter.Get(ctx).Query(ctx, selectExceptionsQuery, pgx.NamedArgs{"scope": scope, "ids": ids})
	if err != nil {
		return nil, fmt.Errorf("withExceptions: %w", err)
	}
	values, err := pgx.CollectRows(rows, pgx.RowToStructByNameLax[exceptionEntity])
	if err != nil {
		return nil, fmt.Errorf("withExceptions: %w", err)
	}
	for _, value := range values {
		index := positions[value.BlockID]
		blocks[index].Exceptions = append(blocks[index].Exceptions, models.CalendarBlockException{OccurrenceDate: value.Date.Format(time.DateOnly), StartsAt: value.StartsAt, DurationMinutes: value.DurationMinutes})
	}
	return blocks, nil
}
func (r *Repository) SetCalendarBlockException(ctx context.Context, scope *uuid.UUID, in models.CalendarBlockExceptionInput) error {
	if scope == nil {
		return apperr.ErrNotFound()
	}
	_, err := r.getter.Get(ctx).Exec(ctx, putExceptionQuery, pgx.NamedArgs{"scope": scope, "id": in.ID, "date": in.OccurrenceDate, "starts_at": in.StartsAt, "duration": in.DurationMinutes})
	if err != nil {
		return fmt.Errorf("SetCalendarBlockException: %w", apperr.HandleConstraintViolation(err))
	}
	return nil
}
func (r *Repository) DeleteCalendarBlockException(ctx context.Context, scope *uuid.UUID, in models.CalendarBlockExceptionFilters) error {
	if scope == nil {
		return apperr.ErrNotFound()
	}
	_, err := r.getter.Get(ctx).Exec(ctx, deleteExceptionQuery, pgx.NamedArgs{"scope": scope, "id": in.ID, "date": in.OccurrenceDate})
	if err != nil {
		return fmt.Errorf("DeleteCalendarBlockException: %w", apperr.HandleConstraintViolation(err))
	}
	return nil
}
