package planning

import (
	"context"
	"errors"
	"fmt"
	api "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/mcp/internal/trackit"
	"github.com/google/uuid"
	"time"
)

type ValidationError struct{ Message string }

func (e *ValidationError) Error() string { return e.Message }
func Apply(ctx context.Context, client *trackit.Client, input api.ApplyPlanningIn) (api.PlanningResult, error) {
	user, err := client.Me(ctx)
	if err != nil {
		return api.PlanningResult{}, err
	}
	location, err := time.LoadLocation(user.TimeZone)
	if err != nil {
		return api.PlanningResult{}, ErrRange
	}
	blocks, err := client.Blocks(ctx)
	if err != nil {
		return api.PlanningResult{}, err
	}
	if len(input.Changes) == 0 || len(input.Changes) > 100 {
		return api.PlanningResult{}, &ValidationError{Message: "invalid_plan: Provide 1–100 explicit task changes."}
	}
	seen := map[uuid.UUID]bool{}
	for _, change := range input.Changes {
		if seen[change.Id] {
			return api.PlanningResult{}, &ValidationError{Message: "invalid_plan: A task occurs more than once."}
		}
		seen[change.Id] = true
		if change.PlannedAt == nil {
			continue
		}
		duration := 60
		if change.DurationMinutes != nil {
			duration = *change.DurationMinutes
		}
		if duration < 1 || duration > 1440 {
			return api.PlanningResult{}, &ValidationError{Message: "invalid_duration: Use 1–1440 minutes."}
		}
		start := change.PlannedAt.In(location)
		day := time.Date(start.Year(), start.Month(), start.Day(), 0, 0, 0, 0, location)
		expanded, err := ExpandBlocks(blocks, day, day.AddDate(0, 0, 2))
		if err != nil {
			return api.PlanningResult{}, err
		}
		end := start.Add(time.Duration(duration) * time.Minute)
		for _, block := range expanded {
			if start.Before(block.EndsAt) && end.After(block.StartsAt) {
				return api.PlanningResult{}, &ValidationError{Message: fmt.Sprintf("blocked_time: Task %s overlaps calendar block %q. Preserve the block; choose another slot.", change.Id, block.Title)}
			}
		}
	}
	result, err := trackit.Decode[api.PlanningResult](client.API.ApplyPlanning(ctx, input))
	return result, err
}
func IsValidation(err error) bool {
	var target *ValidationError
	return errors.As(err, &target) || errors.Is(err, ErrRange)
}
