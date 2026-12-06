package local

import (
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
	c.Data(200, value.Image.ContentType, value.Data)
}
