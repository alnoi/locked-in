package tracker_test

import (
	"testing"
	"time"
)

func TestDateOnlyPlanning(t *testing.T) {
	tests := []struct {
		name string
		run  func(*testing.T, *fixture)
	}{
		{"date_and_time_roundtrip", func(t *testing.T, f *fixture) {
			task := f.request(t, "POST", "/tasks", map[string]any{"title": "Date only", "plannedDate": "2026-12-12", "reminderMode": "notification"}, 201)
			id := task["id"].(string)
			if task["plannedDate"] != "2026-12-12" || task["plannedAt"] != nil {
				t.Fatal("date-only planning acquired a time")
			}
			task = f.request(t, "PATCH", "/tasks/"+id, map[string]any{"plannedAt": "2026-12-12T10:00:00Z"}, 200)
			if task["plannedDate"] != nil || task["plannedAt"] == nil {
				t.Fatal("time did not replace date")
			}
			task = f.request(t, "PATCH", "/tasks/"+id, map[string]any{"plannedDate": "2026-12-13"}, 200)
			if task["plannedAt"] != nil || task["plannedDate"] != "2026-12-13" {
				t.Fatal("date did not replace time")
			}
			f.request(t, "PATCH", "/tasks/"+id, map[string]any{"clearPlannedDate": true, "reminderMode": "none"}, 200)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Invalid", "plannedDate": "2026-12-12", "plannedAt": "2026-12-12T10:00:00Z"}, 400)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Invalid", "plannedDate": "2026-02-30"}, 400)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Alarm", "plannedDate": "2026-12-12", "deadlineAt": "2026-12-12T15:00:00Z", "reminderMode": "alarm"}, 400)
		}},
		{"repeat_requires_planning_and_uses_its_date", func(t *testing.T, f *fixture) {
			f.request(t, "POST", "/tasks", map[string]any{"title": "No date", "recurrence": recurrenceRule("schedule", 2)}, 400)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Deadline only", "deadlineDate": "2026-12-12", "recurrence": recurrenceRule("schedule", 2)}, 400)
			task := f.request(t, "POST", "/tasks", map[string]any{"title": "Daily", "plannedDate": "2026-12-12", "recurrence": recurrenceRule("schedule", 2)}, 201)
			id := task["id"].(string)
			if task["recurrence"].(map[string]any)["date"] != "2026-12-12" {
				t.Fatal("repeat did not derive planning date")
			}
			items := recurrenceTasks(t, f)
			if len(items) != 2 || items[1]["plannedDate"] != "2026-12-13" || items[1]["plannedAt"] != nil {
				t.Fatal("date-only recurrence shifted incorrectly")
			}
			f.request(t, "PATCH", "/tasks/"+id, map[string]any{"clearPlannedDate": true}, 400)
			f.request(t, "PATCH", "/tasks/"+id, map[string]any{"clearPlannedDate": true, "clearRecurrence": true}, 200)
		}},
		{"future_edit_does_not_double_shift", func(t *testing.T, f *fixture) {
			task := f.request(t, "POST", "/tasks", map[string]any{"title": "Daily", "plannedDate": "2026-12-12", "recurrence": recurrenceRule("schedule", 2)}, 201)
			id := task["id"].(string)
			updated := f.request(t, "PATCH", "/tasks/"+id, map[string]any{"plannedDate": "2026-12-14", "recurrenceScope": "future", "recurrence": recurrenceRule("schedule", 2)}, 200)
			if updated["plannedDate"] != "2026-12-14" || updated["recurrence"].(map[string]any)["date"] != "2026-12-14" {
				t.Fatal("future edit shifted root twice")
			}
			items := recurrenceTasks(t, f)
			if len(items) != 2 || items[1]["plannedDate"] != "2026-12-15" {
				t.Fatal("future repeat date mismatch")
			}
			from := time.Date(2026, 12, 14, 0, 0, 0, 0, time.UTC).Format(time.RFC3339)
			to := time.Date(2026, 12, 16, 0, 0, 0, 0, time.UTC).Format(time.RFC3339)
			f.request(t, "GET", "/tasks?plannedFrom="+from+"&plannedTo="+to, nil, 200)
		}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) { tt.run(t, newTagFixture(t)) })
	}
}
