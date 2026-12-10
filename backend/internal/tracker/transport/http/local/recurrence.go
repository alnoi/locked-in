package local

import (
	"time"

	tracker_genapi "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	apphttp "github.com/alnoi/locked-in/backend/internal/app/http"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

func (h *Handlers) TaskRecurrenceAction(c *gin.Context, id uuid.UUID) {
	var in tracker_genapi.RecurrenceActionIn
	if err := apphttp.DecodeJSON(c, &in); err != nil {
		apperr.WriteError(c, err)
		return
	}
	if in.CompletedAt != nil && in.CompletedAt.After(time.Now().Add(5*time.Minute)) {
		apperr.WriteError(c, apperr.ErrValidation())
		return
	}
	value, err := h.usecase.RecurrenceAction(c.Request.Context(), h.actor(c), id, in.Action, in.CompletedAt)
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	c.JSON(200, mapTaskToOut(value))
}
func mapRecurrenceRule(value *tracker_genapi.RecurrenceRule) (*models.RecurrenceRule, error) {
	if value == nil {
		return nil, nil
	}
	rule := models.RecurrenceRule{ID: value.ID, Mode: value.Mode, Frequency: value.Frequency, Interval: value.Interval, StartDate: value.StartDate, TimeZone: value.TimeZone, EndDate: value.EndDate, Count: value.Count}
	if value.Weekdays != nil {
		rule.Weekdays = *value.Weekdays
	}
	if err := models.ValidateRecurrence(rule); err != nil {
		return nil, err
	}
	return &rule, nil
}
func mapRecurrenceRuleOut(value models.RecurrenceRule) tracker_genapi.RecurrenceRule {
	return tracker_genapi.RecurrenceRule{ID: value.ID, Mode: value.Mode, Frequency: value.Frequency, Interval: value.Interval, StartDate: value.StartDate, TimeZone: value.TimeZone, EndDate: value.EndDate, Count: value.Count, Weekdays: &value.Weekdays}
}
func mapRecurrenceOut(value *models.TaskRecurrence) *tracker_genapi.TaskRecurrence {
	if value == nil {
		return nil
	}
	out := tracker_genapi.TaskRecurrence{SeriesID: value.SeriesID, Rule: mapRecurrenceRuleOut(value.Rule), Date: value.Date, Index: value.Index, Skipped: value.Skipped, Exception: value.Exception, Active: value.Active, CompletedAt: value.CompletedAt}
	if value.Template != nil {
		template := *value.Template
		template.Recurrence = nil
		mapped := mapTaskToOut(template)
		out.Template = &mapped
	}
	return &out
}
