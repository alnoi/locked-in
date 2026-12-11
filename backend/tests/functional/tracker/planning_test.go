package tracker_test

import (
	"testing"
	"time"
)

func TestPlanningPreviewAtomicityAndVersions(t *testing.T) {
	f := newTagFixture(t)
	start := time.Now().UTC().Truncate(time.Hour).Add(24 * time.Hour)
	first := f.request(t, "POST", "/tasks", map[string]any{"title": "First"}, 201)
	second := f.request(t, "POST", "/tasks", map[string]any{"title": "Second"}, 201)
	changes := []map[string]any{
		{"id": first["id"], "expectedUpdatedAt": first["updatedAt"], "plannedAt": start.Format(time.RFC3339), "durationMinutes": 60},
		{"id": second["id"], "expectedUpdatedAt": second["updatedAt"], "plannedAt": start.Add(time.Hour).Format(time.RFC3339), "durationMinutes": 60},
	}
	preview := f.request(t, "POST", "/tasks/planning", map[string]any{"changes": changes, "preview": true}, 200)
	if preview["applied"] != false {
		t.Fatal("preview applied changes")
	}
	before := f.request(t, "GET", "/tasks/"+first["id"].(string), nil, 200)
	if before["plannedAt"] != nil {
		t.Fatal("preview persisted planning")
	}
	changes[1]["expectedUpdatedAt"] = start.Add(-time.Hour).Format(time.RFC3339)
	f.request(t, "POST", "/tasks/planning", map[string]any{"changes": changes}, 409)
	before = f.request(t, "GET", "/tasks/"+first["id"].(string), nil, 200)
	if before["plannedAt"] != nil {
		t.Fatal("partial write on conflict")
	}
	changes[1]["expectedUpdatedAt"] = second["updatedAt"]
	applied := f.request(t, "POST", "/tasks/planning", map[string]any{"changes": changes}, 200)
	if applied["applied"] != true || len(applied["after"].([]any)) != 2 {
		t.Fatal("batch not applied")
	}
	f.request(t, "PATCH", "/tasks/"+first["id"].(string), map[string]any{"title": "Do not overwrite", "expectedUpdatedAt": first["updatedAt"]}, 409)
	f.request(t, "POST", "/tasks/planning", map[string]any{"changes": changes}, 409)
}
func TestPlanningParallelism(t *testing.T) {
	tests := []struct {
		name   string
		count  int
		allow  bool
		status int
	}{{name: "single", count: 1, status: 200}, {name: "default_overlap_rejected", count: 2, status: 409}, {name: "two_explicitly_allowed", count: 2, allow: true, status: 200}, {name: "three_always_rejected", count: 3, allow: true, status: 409}}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			start := time.Now().UTC().Truncate(time.Hour).Add(48 * time.Hour)
			changes := []map[string]any{}
			for index := 0; index < tt.count; index++ {
				task := f.request(t, "POST", "/tasks", map[string]any{"title": "Focus"}, 201)
				changes = append(changes, map[string]any{"id": task["id"], "expectedUpdatedAt": task["updatedAt"], "plannedAt": start.Format(time.RFC3339), "durationMinutes": 60})
			}
			f.request(t, "POST", "/tasks/planning", map[string]any{"changes": changes, "allowOverlap": tt.allow}, tt.status)
			if tt.status != 200 {
				for _, change := range changes {
					task := f.request(t, "GET", "/tasks/"+change["id"].(string), nil, 200)
					if task["plannedAt"] != nil {
						t.Fatal("failed batch partially applied")
					}
				}
			}
		})
	}
}

func TestPlanningPreservesCalendarBlocks(t *testing.T) {
	f := newTagFixture(t)
	start := time.Now().UTC().Truncate(time.Hour).Add(24 * time.Hour)
	f.request(t, "POST", "/calendar-blocks", map[string]any{"title": "Lunch", "kind": "lunch", "startsAt": start.Format(time.RFC3339), "durationMinutes": 60, "weekdays": []int{}, "timeZone": "UTC"}, 201)
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "Focus"}, 201)
	change := map[string]any{"id": task["id"], "expectedUpdatedAt": task["updatedAt"], "plannedAt": start.Format(time.RFC3339), "durationMinutes": 30}
	f.request(t, "POST", "/tasks/planning", map[string]any{"changes": []any{change}}, 409)
	loaded := f.request(t, "GET", "/tasks/"+task["id"].(string), nil, 200)
	if loaded["plannedAt"] != nil {
		t.Fatal("blocked plan was saved")
	}
	change["plannedAt"] = start.Add(time.Hour).Format(time.RFC3339)
	f.request(t, "POST", "/tasks/planning", map[string]any{"changes": []any{change}}, 200)
}
