package recurrence

import (
	"context"
	"encoding/json"
	"fmt"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/alnoi/locked-in/backend/pkg/transaction_manager"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type Repository struct{ getter *transaction_manager.Getter }

func New(getter *transaction_manager.Getter) *Repository { return &Repository{getter: getter} }
func (r *Repository) GetSeries(ctx context.Context, in models.SeriesFilters) ([]models.TaskSeries, error) {
	if in.Scope == nil {
		return nil, apperr.ErrNotFound()
	}
	rows, err := r.getter.Get(ctx).Query(ctx, getSeriesQuery, pgx.NamedArgs{"scope": in.Scope, "id": in.ID, "active": in.ActiveOnly})
	if err != nil {
		return nil, fmt.Errorf("GetSeries: %w", err)
	}
	entities, err := pgx.CollectRows(rows, pgx.RowToStructByNameLax[seriesEntity])
	if err != nil {
		return nil, fmt.Errorf("GetSeries: %w", err)
	}
	out := make([]models.TaskSeries, 0, len(entities))
	for _, item := range entities {
		value, err := mapSeries(item)
		if err != nil {
			return nil, err
		}
		out = append(out, value)
	}
	return out, nil
}
func (r *Repository) PutSeries(ctx context.Context, scope *uuid.UUID, in models.TaskSeries) error {
	if scope == nil {
		return apperr.ErrNotFound()
	}
	rule, err := json.Marshal(in.Rule)
	if err != nil {
		return fmt.Errorf("PutSeries rule: %w", err)
	}
	template, err := json.Marshal(in.Template)
	if err != nil {
		return fmt.Errorf("PutSeries template: %w", err)
	}
	tag, err := r.getter.Get(ctx).Exec(ctx, putSeriesQuery, pgx.NamedArgs{"id": in.ID, "scope": scope, "root": in.RootTaskID, "rule": rule, "template": template, "cursor": in.Cursor, "active": in.Active})
	if err != nil {
		return fmt.Errorf("PutSeries: %w", apperr.HandleConstraintViolation(err))
	}
	if tag.RowsAffected() != 1 {
		return apperr.ErrConflict()
	}
	return nil
}
func (r *Repository) GetOccurrences(ctx context.Context, in models.OccurrenceFilters) ([]models.TaskOccurrence, error) {
	if in.Scope == nil {
		return nil, apperr.ErrNotFound()
	}
	rows, err := r.getter.Get(ctx).Query(ctx, getOccurrencesQuery, pgx.NamedArgs{"scope": in.Scope, "series": in.SeriesID, "index": in.Index, "tasks": in.TaskIDs, "all_tasks": len(in.TaskIDs) == 0})
	if err != nil {
		return nil, fmt.Errorf("GetOccurrences: %w", err)
	}
	entities, err := pgx.CollectRows(rows, pgx.RowToStructByNameLax[occurrenceEntity])
	if err != nil {
		return nil, fmt.Errorf("GetOccurrences: %w", err)
	}
	out := make([]models.TaskOccurrence, 0, len(entities))
	for _, value := range entities {
		out = append(out, mapOccurrence(value))
	}
	return out, nil
}
func (r *Repository) PutOccurrence(ctx context.Context, scope *uuid.UUID, in models.TaskOccurrence) error {
	if scope == nil {
		return apperr.ErrNotFound()
	}
	tag, err := r.getter.Get(ctx).Exec(ctx, putOccurrenceQuery, pgx.NamedArgs{"scope": scope, "task": in.TaskID, "series": in.SeriesID, "index": in.Index, "date": in.Date, "completed_at": in.CompletedAt, "removed": in.RemovedBySeries, "skipped": in.Skipped, "exception": in.Exception})
	if err != nil {
		return fmt.Errorf("PutOccurrence: %w", apperr.HandleConstraintViolation(err))
	}
	if tag.RowsAffected() != 1 {
		return apperr.ErrNotFound()
	}
	return nil
}
func (r *Repository) DetachOccurrence(ctx context.Context, scope *uuid.UUID, id uuid.UUID) error {
	if scope == nil {
		return apperr.ErrNotFound()
	}
	_, err := r.getter.Get(ctx).Exec(ctx, detachQuery, pgx.NamedArgs{"scope": scope, "task": id})
	if err != nil {
		return fmt.Errorf("DetachOccurrence: %w", err)
	}
	return nil
}
