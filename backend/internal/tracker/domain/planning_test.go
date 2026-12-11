package domain

import (
	"testing"
	"time"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func TestPlanningBoundaryAndReadOnlyRules(t *testing.T) {
	id := uuid.New()
	updated := time.Now().UTC()
	start := updated.Add(time.Hour)
	duration := 60
	tests := []struct {
		name    string
		task    models.Task
		change  models.PlanningChange
		allowed bool
	}{
		{name: "dated_task", task: models.Task{ID: id, UpdatedAt: updated}, change: models.PlanningChange{ID: id, ExpectedUpdatedAt: updated, PlannedAt: &start, DurationMinutes: &duration}, allowed: true},
		{name: "completed", task: models.Task{ID: id, UpdatedAt: updated, Completed: true}, change: models.PlanningChange{ID: id, ExpectedUpdatedAt: updated, PlannedAt: &start, DurationMinutes: &duration}},
		{name: "project", task: models.Task{ID: id, UpdatedAt: updated, IsProject: true}, change: models.PlanningChange{ID: id, ExpectedUpdatedAt: updated, PlannedAt: &start, DurationMinutes: &duration}},
		{name: "stale", task: models.Task{ID: id, UpdatedAt: updated}, change: models.PlanningChange{ID: id, ExpectedUpdatedAt: updated.Add(-time.Second), ClearPlanning: true}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := PlanningUpdate(tt.task, tt.change)
			if (err == nil) != tt.allowed {
				t.Fatalf("allowed=%v err=%v", tt.allowed, err)
			}
		})
	}
}
