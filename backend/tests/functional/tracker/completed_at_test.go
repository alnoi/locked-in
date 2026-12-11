package tracker_test

import (
	"testing"
	"time"

	"github.com/AlekSi/pointer"
)

func TestTaskCompletionTimestamp(t *testing.T) {
	tests := []struct {
		name        string
		completedAt *time.Time
		recurring   bool
	}{
		{name: "ordinary_explicit", completedAt: pointer.To(time.Date(2026, 11, 10, 12, 30, 0, 0, time.UTC))},
		{name: "ordinary_server_time"},
		{name: "recurring_explicit", completedAt: pointer.To(time.Date(2026, 11, 10, 12, 30, 0, 0, time.UTC)), recurring: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			in := map[string]any{"title": "Completion history"}
			if tt.recurring {
				in["recurrence"] = recurrenceRule("schedule", 2)
				in["plannedDate"] = time.Now().UTC().Format("2006-01-02")
			}
			created := f.request(t, "POST", "/tasks", in, 201)
			id := created["id"].(string)
			assertTaskCompletedAt(t, created, nil)
			var body any
			if tt.completedAt != nil {
				body = map[string]any{"completedAt": tt.completedAt.Format(time.RFC3339)}
			}
			before := time.Now().UTC()
			done := f.request(t, "POST", "/tasks/"+id+"/complete", body, 200)
			after := time.Now().UTC()
			completedAt, err := time.Parse(time.RFC3339Nano, done["completedAt"].(string))
			if err != nil {
				t.Fatal(err)
			}
			if tt.completedAt != nil && !completedAt.Equal(*tt.completedAt) {
				t.Fatalf("completedAt=%s want=%s", completedAt, *tt.completedAt)
			}
			if tt.completedAt == nil && (completedAt.Before(before) || completedAt.After(after)) {
				t.Fatalf("server completedAt=%s outside [%s, %s]", completedAt, before, after)
			}
			if tt.recurring {
				assertTaskCompletedAt(t, done["recurrence"].(map[string]any), &completedAt)
			}
			repeated := f.request(t, "POST", "/tasks/"+id+"/complete", map[string]any{"completedAt": completedAt.Add(-time.Hour).Format(time.RFC3339Nano)}, 200)
			assertTaskCompletedAt(t, repeated, &completedAt)
			if repeated["updatedAt"] != done["updatedAt"] {
				t.Fatal("repeated completion changed history")
			}
			if tt.recurring {
				for _, action := range []string{"stop", "skip", "unskip", "restoreFuture"} {
					assertCompletedTaskReadOnly(t, f.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": action}, 409))
				}
			}
			rejected := f.request(t, "PATCH", "/tasks/"+id, map[string]any{"title": "Edited after completion"}, 409)
			if rejected["code"] != "task_completed_readonly" {
				t.Fatalf("error=%v", rejected)
			}
			loaded := f.request(t, "GET", "/tasks/"+id, nil, 200)
			assertTaskCompletedAt(t, loaded, &completedAt)
			listed := f.request(t, "GET", "/tasks?completed=true", nil, 200)
			for _, item := range listed["items"].([]any) {
				value := item.(map[string]any)
				if value["id"] == id {
					assertTaskCompletedAt(t, value, &completedAt)
				}
			}
			f.request(t, "DELETE", "/tasks/"+id, nil, 204)
			restored := f.request(t, "POST", "/tasks/"+id+"/restore", nil, 200)
			assertTaskCompletedAt(t, restored, &completedAt)
			reopened := f.request(t, "POST", "/tasks/"+id+"/reopen", nil, 200)
			assertTaskCompletedAt(t, reopened, nil)
			if tt.recurring {
				skipped := f.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": "skip"}, 200)
				assertTaskCompletedAt(t, skipped, nil)
				if skipped["completed"] != false {
					t.Fatal("skipped occurrence became completed")
				}
				f.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": "unskip"}, 200)
			}
			nextCompletion := completedAt.Add(-2 * time.Hour)
			completedAgain := f.request(t, "POST", "/tasks/"+id+"/complete", map[string]any{"completedAt": nextCompletion.Format(time.RFC3339Nano)}, 200)
			assertTaskCompletedAt(t, completedAgain, &nextCompletion)
		})
	}
}

func assertTaskCompletedAt(t *testing.T, task map[string]any, expected *time.Time) {
	t.Helper()
	value, exists := task["completedAt"]
	if expected == nil {
		if exists {
			t.Fatalf("unexpected completedAt=%v", value)
		}
		return
	}
	text, ok := value.(string)
	if !ok {
		t.Fatalf("completedAt=%v want=%s", value, *expected)
	}
	actual, err := time.Parse(time.RFC3339Nano, text)
	if err != nil {
		t.Fatal(err)
	}
	if !actual.Equal(*expected) {
		t.Fatalf("completedAt=%s want=%s", actual, *expected)
	}
}
