package local

import (
	"github.com/AlekSi/pointer"
	tracker_genapi "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	apphttp "github.com/alnoi/locked-in/backend/internal/app/http"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/gin-gonic/gin"
)

func (h *Handlers) ApplyPlanning(c *gin.Context) {
	var request tracker_genapi.ApplyPlanningIn
	if err := apphttp.DecodeJSON(c, &request); err != nil {
		apperr.WriteError(c, err)
		return
	}
	in := models.ApplyPlanningIn{Preview: pointer.Get(request.Preview), AllowOverlap: pointer.Get(request.AllowOverlap)}
	for _, change := range request.Changes {
		in.Changes = append(in.Changes, models.PlanningChange{ID: change.Id, ExpectedUpdatedAt: change.ExpectedUpdatedAt, PlannedAt: change.PlannedAt, PlannedDate: change.PlannedDate, DurationMinutes: change.DurationMinutes, ClearPlanning: pointer.Get(change.ClearPlanning), ClearDuration: pointer.Get(change.ClearDuration)})
	}
	value, err := h.usecase.ApplyPlanning(c.Request.Context(), h.actor(c), in)
	if err != nil {
		apperr.WriteError(c, err)
		return
	}
	out := tracker_genapi.PlanningResult{Applied: value.Applied, Before: []tracker_genapi.TaskOut{}, After: []tracker_genapi.TaskOut{}}
	for _, task := range value.Before {
		out.Before = append(out.Before, mapTaskToOut(task))
	}
	for _, task := range value.After {
		out.After = append(out.After, mapTaskToOut(task))
	}
	c.JSON(200, out)
}
