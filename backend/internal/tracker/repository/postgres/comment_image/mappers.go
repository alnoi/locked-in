package comment_image

import "github.com/alnoi/locked-in/backend/internal/tracker/models"

func entityToModel(value entity) models.CommentImage {
	return models.CommentImage{ID: value.ID, CommentID: value.CommentID, ContentType: value.ContentType, FileName: value.FileName, ByteSize: value.ByteSize}
}
