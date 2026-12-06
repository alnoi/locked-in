package comment_image

import (
	"context"
	"errors"
	"fmt"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/alnoi/locked-in/backend/pkg/transaction_manager"
	"github.com/jackc/pgx/v5"
)

type Repository struct{ getter *transaction_manager.Getter }

func New(getter *transaction_manager.Getter) *Repository { return &Repository{getter: getter} }
func (r *Repository) GetCommentImages(ctx context.Context, filters models.GetCommentImagesFilters) ([]models.CommentImage, error) {
	if filters.Scope == nil {
		return nil, apperr.ErrNotFound()
	}
	if len(filters.CommentIDs) == 0 {
		return []models.CommentImage{}, nil
	}
	rows, err := r.getter.Get(ctx).Query(ctx, metadataQuery, pgx.NamedArgs{"scope": filters.Scope, "comment_ids": filters.CommentIDs, "include_deleted": filters.IncludeDeleted})
	if err != nil {
		return nil, fmt.Errorf("GetCommentImages: %w", err)
	}
	values, err := pgx.CollectRows(rows, pgx.RowToStructByNameLax[entity])
	if err != nil {
		return nil, fmt.Errorf("GetCommentImages: %w", err)
	}
	result := make([]models.CommentImage, 0, len(values))
	for _, value := range values {
		result = append(result, entityToModel(value))
	}
	return result, nil
}
func (r *Repository) GetCommentImage(ctx context.Context, in models.GetCommentImageIn) (models.CommentImageData, error) {
	if in.Scope == nil {
		return models.CommentImageData{}, apperr.ErrNotFound()
	}
	rows, err := r.getter.Get(ctx).Query(ctx, dataQuery, pgx.NamedArgs{"scope": in.Scope, "comment_id": in.CommentID, "id": in.ImageID})
	if err != nil {
		return models.CommentImageData{}, fmt.Errorf("GetCommentImage: %w", err)
	}
	value, err := pgx.CollectOneRow(rows, pgx.RowToStructByNameLax[entity])
	if errors.Is(err, pgx.ErrNoRows) {
		return models.CommentImageData{}, apperr.ErrNotFound()
	}
	if err != nil {
		return models.CommentImageData{}, fmt.Errorf("GetCommentImage: %w", err)
	}
	return models.CommentImageData{Image: entityToModel(value), Data: value.Data}, nil
}
func (r *Repository) SetCommentImages(ctx context.Context, in models.SetCommentImagesIn) error {
	if in.Scope == nil {
		return apperr.ErrNotFound()
	}
	if _, err := r.getter.Get(ctx).Exec(ctx, hideQuery, pgx.NamedArgs{"scope": in.Scope, "comment_id": in.CommentID}); err != nil {
		return fmt.Errorf("SetCommentImages: %w", err)
	}
	for position, value := range in.Images {
		arguments := pgx.NamedArgs{"scope": in.Scope, "comment_id": in.CommentID, "id": value.ID, "position": position}
		query := restoreQuery
		if len(value.Data) > 0 {
			query = insertQuery
			arguments["content_type"] = value.ContentType
			arguments["file_name"] = value.FileName
			arguments["data"] = value.Data
		}
		tag, err := r.getter.Get(ctx).Exec(ctx, query, arguments)
		if err != nil {
			return fmt.Errorf("SetCommentImages: %w", apperr.HandleConstraintViolation(err))
		}
		if tag.RowsAffected() != 1 {
			return apperr.ErrInvalidAttachment()
		}
	}
	return nil
}
