package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) GetComments(ctx context.Context, scope *uuid.UUID, filters models.GetCommentsFilters) (models.GetCommentsOut, error) {
	filters.Scope = scope
	items, err := u.dependencies.Comments.GetComments(ctx, filters)
	if err != nil {
		return models.GetCommentsOut{}, err
	}
	total, err := u.dependencies.Comments.GetCommentsCount(ctx, filters)
	if err != nil {
		return models.GetCommentsOut{}, err
	}
	items, err = u.decorateCommentImages(ctx, scope, items)
	if err != nil {
		return models.GetCommentsOut{}, err
	}
	return models.GetCommentsOut{Items: items, Total: total}, nil
}
func (u *UseCase) GetComment(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.Comment, error) {
	values, err := u.dependencies.Comments.GetComments(ctx, models.GetCommentsFilters{ID: &id, Scope: scope})
	if err != nil {
		return models.Comment{}, err
	}
	if len(values) == 0 {
		return models.Comment{}, apperr.ErrNotFound()
	}
	values, err = u.decorateCommentImages(ctx, scope, values)
	if err != nil {
		return models.Comment{}, err
	}
	return values[0], nil
}
func (u *UseCase) CreateComment(ctx context.Context, scope *uuid.UUID, in *models.CreateCommentIn) (models.Comment, error) {
	var result models.Comment
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		in.OwnerID = *scope
		value := models.Comment{Text: in.Text, TaskID: in.TaskID, Images: make([]models.CommentImage, len(in.Images))}
		if err := models.ValidateCommentImages(in.Images); err != nil {
			return err
		}
		if err := u.validateComment(ctx, scope, value); err != nil {
			return err
		}
		created, err := u.dependencies.Comments.CreateComment(ctx, in)
		if err != nil {
			return err
		}
		if err := u.dependencies.CommentImages.SetCommentImages(ctx, models.SetCommentImagesIn{Scope: scope, CommentID: created.ID, Images: in.Images}); err != nil {
			return err
		}
		result, err = u.GetComment(ctx, scope, created.ID)
		if err != nil {
			return err
		}
		return models.ValidateCommentImageSizes(result.Images)
	})
	return result, err
}
func (u *UseCase) UpdateComment(ctx context.Context, scope *uuid.UUID, in *models.UpdateCommentIn) (models.Comment, error) {
	var result models.Comment
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		current, err := u.GetComment(ctx, scope, in.ID)
		if err != nil {
			return err
		}
		if in.Images != nil {
			if err := models.ValidateCommentImages(*in.Images); err != nil {
				return err
			}
		}
		value, err := domain.ApplyCommentUpdate(current, in)
		if err != nil {
			return err
		}
		if err := u.validateComment(ctx, scope, value); err != nil {
			return err
		}
		updated, err := u.dependencies.Comments.UpdateComment(ctx, scope, in)
		if err != nil {
			return err
		}
		if in.Images != nil {
			if err := u.dependencies.CommentImages.SetCommentImages(ctx, models.SetCommentImagesIn{Scope: scope, CommentID: updated.ID, Images: *in.Images}); err != nil {
				return err
			}
		}
		result, err = u.GetComment(ctx, scope, updated.ID)
		if err != nil {
			return err
		}
		return models.ValidateCommentImageSizes(result.Images)
	})
	return result, err
}
func (u *UseCase) DeleteComment(ctx context.Context, scope *uuid.UUID, id uuid.UUID) error {
	return u.mutate(ctx, scope, func(ctx context.Context) error {
		comment, err := u.GetComment(ctx, scope, id)
		if err != nil {
			return err
		}
		task, err := u.GetTask(ctx, scope, comment.TaskID)
		if err != nil {
			return err
		}
		if err := models.ValidateTaskEditable(task); err != nil {
			return err
		}
		affected, err := u.dependencies.Comments.SoftDeleteComment(ctx, models.DeleteCommentFilters{ID: &id, Scope: scope})
		if err != nil {
			return err
		}
		if affected == 0 {
			return apperr.ErrNotFound()
		}
		return nil
	})
}
func (u *UseCase) validateComment(ctx context.Context, scope *uuid.UUID, value models.Comment) error {
	if err := models.ValidateNote(value.Text, len(value.Images)); err != nil {
		return err
	}
	if err := models.ValidateCommentImageSizes(value.Images); err != nil {
		return err
	}
	task, err := u.GetTask(ctx, scope, value.TaskID)
	if err != nil {
		return err
	}
	return models.ValidateTaskEditable(task)
}

func (u *UseCase) RestoreComment(ctx context.Context, scope *uuid.UUID, id uuid.UUID) (models.Comment, error) {
	var result models.Comment
	err := u.mutate(ctx, scope, func(ctx context.Context) error {
		live, err := u.dependencies.Comments.GetComments(ctx, models.GetCommentsFilters{Scope: scope, ID: &id})
		if err != nil {
			return err
		}
		if len(live) > 0 {
			result, err = u.GetComment(ctx, scope, id)
			return err
		}
		if err := u.dependencies.Comments.RestoreComment(ctx, scope, id); err != nil {
			return err
		}
		value, err := u.GetComment(ctx, scope, id)
		if err != nil {
			return err
		}
		if err := u.validateComment(ctx, scope, value); err != nil {
			return err
		}
		result = value
		return nil
	})
	return result, err
}
