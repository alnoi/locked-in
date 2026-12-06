package domain

import (
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func ApplyCommentUpdate(value models.Comment, in *models.UpdateCommentIn) (models.Comment, error) {
	if in.Text != nil {
		value.Text = *in.Text
	}
	if in.Images != nil {
		value.Images = make([]models.CommentImage, len(*in.Images))
	}
	return value, nil
}
