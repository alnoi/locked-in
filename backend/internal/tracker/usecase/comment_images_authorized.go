package usecase

import (
	"context"

	identity "github.com/alnoi/locked-in/backend/internal/identity/models"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func (u *AuthorizedUseCase) GetCommentImage(ctx context.Context, actor identity.Actor, in models.GetCommentImageIn) (models.CommentImageData, error) {
	if err := actor.Require(); err != nil {
		return models.CommentImageData{}, err
	}
	return u.core.GetCommentImage(ctx, actor.Scope(), in)
}
