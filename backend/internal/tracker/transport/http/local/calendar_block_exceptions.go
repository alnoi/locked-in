package local

import (
	tracker_genapi "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	apphttp "github.com/alnoi/locked-in/backend/internal/app/http"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

func (h *Handlers) SetCalendarBlockException(c *gin.Context, id uuid.UUID, date string) {
	var request tracker_genapi.CalendarBlockExceptionInput
	if err := apphttp.DecodeJSON(c, &request); err != nil {
		apperr.WriteError(c, err)
		return
	}
	in := models.CalendarBlockExceptionInput{ID: id, CalendarBlockException: models.CalendarBlockException{OccurrenceDate: date, StartsAt: request.StartsAt, DurationMinutes: request.DurationMinutes}}
	if err := models.ValidateCalendarBlockException(in.CalendarBlockException); err != nil {
		apperr.WriteError(c, err)
		return
	}
	value, err := h.usecase.SetCalendarBlockException(c.Request.Context(), h.actor(c), in)
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.JSON(200, mapCalendarBlockOut(value))
}
func (h *Handlers) DeleteCalendarBlockException(c *gin.Context, id uuid.UUID, date string) {
	in := models.CalendarBlockExceptionFilters{ID: id, OccurrenceDate: date}
	if err := models.ValidateCalendarBlockExceptionDate(date); err != nil {
		apperr.WriteError(c, err)
		return
	}
	value, err := h.usecase.DeleteCalendarBlockException(c.Request.Context(), h.actor(c), in)
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.JSON(200, mapCalendarBlockOut(value))
}
