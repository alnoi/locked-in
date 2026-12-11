package http

import (
	tracker_genapi "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/gin-gonic/gin"
)

func (h *AuthHandlers) GetIntegrationToken(c *gin.Context) {
	value, err := h.profile.GetIntegrationToken(c.Request.Context(), h.Actor(c))
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.Header("Cache-Control", "no-store")
	c.JSON(200, tracker_genapi.IntegrationTokenStatus{Exists: value.Exists, CreatedAt: value.CreatedAt})
}
func (h *AuthHandlers) RotateIntegrationToken(c *gin.Context) {
	value, err := h.profile.RotateIntegrationToken(c.Request.Context(), h.Actor(c))
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.Header("Cache-Control", "no-store")
	c.JSON(201, tracker_genapi.IssuedIntegrationToken{Token: value.Token, CreatedAt: value.CreatedAt})
}
func (h *AuthHandlers) RevokeIntegrationToken(c *gin.Context) {
	if err := h.profile.RevokeIntegrationToken(c.Request.Context(), h.Actor(c)); err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.Status(204)
}
