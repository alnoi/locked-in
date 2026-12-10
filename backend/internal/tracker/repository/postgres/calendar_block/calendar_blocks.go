package calendar_block

import (
	"context"
	"errors"
	"fmt"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/alnoi/locked-in/backend/pkg/transaction_manager"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type Repository struct{ getter *transaction_manager.Getter }

func New(getter *transaction_manager.Getter) *Repository { return &Repository{getter: getter} }
func (r *Repository) GetCalendarBlocks(ctx context.Context, in models.CalendarBlockFilters) ([]models.CalendarBlock, error) {
	if in.Scope == nil {
		return nil, apperr.ErrNotFound()
	}
	rows, err := r.getter.Get(ctx).Query(ctx, selectQuery, pgx.NamedArgs{"scope": in.Scope, "id": in.ID})
	if err != nil {
		return nil, fmt.Errorf("GetCalendarBlocks: %w", err)
	}
	values, err := pgx.CollectRows(rows, pgx.RowToStructByNameLax[entity])
	if err != nil {
		return nil, fmt.Errorf("GetCalendarBlocks: %w", err)
	}
	return r.withExceptions(ctx, in.Scope, entitiesToModels(values))
}
func (r *Repository) CreateCalendarBlock(ctx context.Context, in models.CreateCalendarBlockIn) (models.CalendarBlock, error) {
	id := uuid.New()
	if in.ID != nil {
		id = *in.ID
	}
	return r.write(ctx, createQuery, arguments(in.OwnerID, id, in.CalendarBlockInput))
}
func (r *Repository) UpdateCalendarBlock(ctx context.Context, scope *uuid.UUID, in models.UpdateCalendarBlockIn) (models.CalendarBlock, error) {
	if scope == nil {
		return models.CalendarBlock{}, apperr.ErrNotFound()
	}
	return r.write(ctx, updateQuery, arguments(*scope, in.ID, in.CalendarBlockInput))
}
func (r *Repository) DeleteCalendarBlock(ctx context.Context, scope *uuid.UUID, id uuid.UUID) error {
	if scope == nil {
		return apperr.ErrNotFound()
	}
	tag, err := r.getter.Get(ctx).Exec(ctx, deleteQuery, pgx.NamedArgs{"scope": scope, "id": id})
	if err != nil {
		return fmt.Errorf("DeleteCalendarBlock: %w", apperr.HandleConstraintViolation(err))
	}
	if tag.RowsAffected() == 0 {
		return apperr.ErrNotFound()
	}
	return nil
}
func (r *Repository) RestoreCalendarBlock(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.CalendarBlock, error) {
	if scope == nil {
		return models.CalendarBlock{}, apperr.ErrNotFound()
	}
	return r.write(ctx, restoreQuery, pgx.NamedArgs{"scope": scope, "id": id})
}
func (r *Repository) write(ctx context.Context, query string, args pgx.NamedArgs) (models.CalendarBlock, error) {
	rows, err := r.getter.Get(ctx).Query(ctx, query, args)
	if err != nil {
		return models.CalendarBlock{}, fmt.Errorf("write: %w", apperr.HandleConstraintViolation(err))
	}
	value, err := pgx.CollectOneRow(rows, pgx.RowToStructByNameLax[entity])
	if errors.Is(err, pgx.ErrNoRows) {
		return models.CalendarBlock{}, apperr.ErrNotFound()
	}
	if err != nil {
		return models.CalendarBlock{}, fmt.Errorf("write: %w", apperr.HandleConstraintViolation(err))
	}
	block := entityToModel(value)
	values, err := r.withExceptions(ctx, &block.OwnerID, []models.CalendarBlock{block})
	if err != nil {
		return models.CalendarBlock{}, err
	}
	return values[0], nil
}
