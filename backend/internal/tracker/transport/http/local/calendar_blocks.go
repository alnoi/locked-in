package local

import (
	tracker_genapi "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	apphttp "github.com/alnoi/locked-in/backend/internal/app/http"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

func (h *Handlers) GetCalendarBlocks(c *gin.Context) {
	values, err := h.usecase.GetCalendarBlocks(c.Request.Context(), h.actor(c))
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	items := make([]tracker_genapi.CalendarBlockOut, 0, len(values.Items))
	for _, value := range values.Items {
		items = append(items, mapCalendarBlockOut(value))
	}
	c.JSON(200, tracker_genapi.GetCalendarBlocksOut{Items: items, Total: values.Total})
}
func (h *Handlers) CreateCalendarBlock(c *gin.Context) {
	var request tracker_genapi.CreateCalendarBlockIn
	if err := apphttp.DecodeJSON(c, &request); err != nil {
		apperr.WriteError(c, err)
		return
	}
	in, err := mapCalendarBlockInput(tracker_genapi.CalendarBlockInput{Title: request.Title, Kind: tracker_genapi.CalendarBlockInputKind(request.Kind), StartsAt: request.StartsAt, DurationMinutes: request.DurationMinutes, TimeZone: request.TimeZone, Weekdays: request.Weekdays})
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	value, err := h.usecase.CreateCalendarBlock(c.Request.Context(), h.actor(c), models.CreateCalendarBlockIn{ID: request.ID, CalendarBlockInput: in})
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.JSON(201, mapCalendarBlockOut(value))
}
func (h *Handlers) UpdateCalendarBlock(c *gin.Context, id uuid.UUID) {
	var request tracker_genapi.CalendarBlockInput
	if err := apphttp.DecodeJSON(c, &request); err != nil {
		apperr.WriteError(c, err)
		return
	}
	in, err := mapCalendarBlockInput(request)
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	value, err := h.usecase.UpdateCalendarBlock(c.Request.Context(), h.actor(c), models.UpdateCalendarBlockIn{ID: id, CalendarBlockInput: in})
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.JSON(200, mapCalendarBlockOut(value))
}
func (h *Handlers) DeleteCalendarBlock(c *gin.Context, id uuid.UUID) {
	if err := h.usecase.DeleteCalendarBlock(c.Request.Context(), h.actor(c), id); err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.Status(204)
}
func (h *Handlers) RestoreCalendarBlock(c *gin.Context, id uuid.UUID) {
	value, err := h.usecase.RestoreCalendarBlock(c.Request.Context(), h.actor(c), id)
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.JSON(200, mapCalendarBlockOut(value))
}
