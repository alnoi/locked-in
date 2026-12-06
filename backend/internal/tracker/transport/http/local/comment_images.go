package local

import (
	"mime"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

func (h *Handlers) GetCommentImage(c *gin.Context, id uuid.UUID, imageID uuid.UUID) {
	value, err := h.usecase.GetCommentImage(c.Request.Context(), h.actor(c), models.GetCommentImageIn{CommentID: id, ImageID: imageID})
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.Header("Cache-Control", "private, no-store")
	c.Header("X-Content-Type-Options", "nosniff")
	contentType := "application/octet-stream"
	disposition := "attachment"
	if value.Image.ContentType == "image/png" || value.Image.ContentType == "image/jpeg" {
		contentType = value.Image.ContentType
		disposition = "inline"
	}
	c.Header("Content-Disposition", mime.FormatMediaType(disposition, map[string]string{"filename": value.Image.FileName}))
	c.Data(200, contentType, value.Data)
}
