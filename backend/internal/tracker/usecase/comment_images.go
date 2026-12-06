package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) decorateCommentImages(ctx context.Context, scope *uuid.UUID, values []models.Comment) ([]models.Comment, error) {
	ids := make([]uuid.UUID, 0, len(values))
	for _, value := range values {
		ids = append(ids, value.ID)
	}
	images, err := u.dependencies.CommentImages.GetCommentImages(ctx, models.GetCommentImagesFilters{Scope: scope, CommentIDs: ids})
	if err != nil {
		return nil, err
	}
	grouped := map[uuid.UUID][]models.CommentImage{}
	for _, image := range images {
		grouped[image.CommentID] = append(grouped[image.CommentID], image)
	}
	for index := range values {
		values[index].Images = grouped[values[index].ID]
	}
	return values, nil
}
func (u *UseCase) GetCommentImage(ctx context.Context, scope *uuid.UUID, in models.GetCommentImageIn) (models.CommentImageData, error) {
	if _, err := u.GetComment(ctx, scope, in.CommentID); err != nil {
		return models.CommentImageData{}, err
	}
	in.Scope = scope
	return u.dependencies.CommentImages.GetCommentImage(ctx, in)
}
