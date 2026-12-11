package tracker_test

import (
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestCompletedTaskIsReadOnly(t *testing.T) {
	tests := []struct {
		name      string
		isProject bool
	}{
		{name: "task"},
		{name: "project", isProject: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			task := f.request(t, "POST", "/tasks", map[string]any{"title": "Completed history", "isProject": tt.isProject}, 201)
			id := task["id"].(string)
			fileID := uuid.NewString()
			note := f.request(t, "POST", "/comments", map[string]any{"taskID": id, "text": "Original note", "images": []any{map[string]any{"id": fileID, "fileName": "history.txt", "contentType": "text/plain", "data": ""}}}, 201)
			notePath := "/comments/" + note["id"].(string)
			deletedNote := f.request(t, "POST", "/comments", map[string]any{"taskID": id, "text": "Deleted note"}, 201)["id"].(string)
			f.request(t, "DELETE", "/comments/"+deletedNote, nil, 204)
			done := f.request(t, "POST", "/tasks/"+id+"/complete", nil, 200)
			for _, patch := range []map[string]any{
				{"title": "Changed title"},
				{"plannedDate": time.Now().UTC().Format(time.DateOnly)},
				{"ownTagIDs": []string{}},
				{"listID": uuid.NewString()},
				{"clearRecurrence": true},
			} {
				assertCompletedTaskReadOnly(t, f.request(t, "PATCH", "/tasks/"+id, patch, 409))
			}
			for _, mutation := range []struct {
				method string
				path   string
				body   any
			}{
				{method: "POST", path: "/comments", body: map[string]any{"taskID": id, "text": "New note"}},
				{method: "PATCH", path: notePath, body: map[string]any{"text": "Changed note"}},
				{method: "PATCH", path: notePath, body: map[string]any{"images": []any{}}},
				{method: "PATCH", path: notePath, body: map[string]any{"images": []any{map[string]any{"id": uuid.NewString(), "fileName": "new.txt", "contentType": "text/plain", "data": ""}}}},
				{method: "DELETE", path: notePath},
				{method: "POST", path: "/comments/" + deletedNote + "/restore"},
			} {
				assertCompletedTaskReadOnly(t, f.request(t, mutation.method, mutation.path, mutation.body, 409))
			}
			unchanged := f.request(t, "GET", "/tasks/"+id, nil, 200)
			if unchanged["title"] != "Completed history" || unchanged["completedAt"] != done["completedAt"] {
				t.Fatalf("completed task changed: %v", unchanged)
			}
			unchangedNote := f.request(t, "GET", notePath, nil, 200)
			if unchangedNote["text"] != "Original note" || len(unchangedNote["images"].([]any)) != 1 {
				t.Fatal("completed task note changed")
			}
			f.request(t, "GET", "/comments/"+deletedNote, nil, 404)
			verifyNoteFile(t, f, notePath+"/images/"+fileID, "history.txt", []byte{})
			restoredLive := f.request(t, "POST", "/tasks/"+id+"/restore", nil, 200)
			if restoredLive["updatedAt"] != unchanged["updatedAt"] || restoredLive["completedAt"] != done["completedAt"] {
				t.Fatal("idempotent task restore changed history")
			}
			f.request(t, "DELETE", "/tasks/"+id, nil, 204)
			f.request(t, "POST", "/tasks/"+id+"/restore", nil, 200)
			restoredNote := f.request(t, "POST", notePath+"/restore", nil, 200)
			if restoredNote["updatedAt"] != note["updatedAt"] || restoredNote["text"] != "Original note" {
				t.Fatal("delete undo changed existing note")
			}
			f.request(t, "POST", "/tasks/"+id+"/reopen", nil, 200)
			f.request(t, "PATCH", "/tasks/"+id, map[string]any{"title": "Editable again"}, 200)
			f.request(t, "PATCH", notePath, map[string]any{"text": "Editable again"}, 200)
			f.request(t, "POST", "/tasks/"+id+"/complete", nil, 200)
			f.request(t, "DELETE", "/tasks/"+id, nil, 204)
			f.request(t, "GET", "/tasks/"+id, nil, 404)
		})
	}
}

func TestCompletedProjectRejectsNewChildren(t *testing.T) {
	tests := []struct {
		name             string
		fromOtherProject bool
	}{
		{name: "from_inbox"},
		{name: "from_another_project", fromOtherProject: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			projectID := f.request(t, "POST", "/tasks", map[string]any{"title": "Project", "isProject": true}, 201)["id"].(string)
			existingID := f.request(t, "POST", "/tasks", map[string]any{"title": "Existing child", "parentID": projectID}, 201)["id"].(string)
			incoming := map[string]any{"title": "Incoming task"}
			if tt.fromOtherProject {
				incoming["parentID"] = f.request(t, "POST", "/tasks", map[string]any{"title": "Source", "isProject": true}, 201)["id"]
			}
			incomingID := f.request(t, "POST", "/tasks", incoming, 201)["id"].(string)
			f.request(t, "POST", "/tasks/"+projectID+"/complete", nil, 200)
			assertCompletedTaskReadOnly(t, f.request(t, "POST", "/tasks", map[string]any{"title": "New child", "parentID": projectID}, 409))
			assertCompletedTaskReadOnly(t, f.request(t, "PATCH", "/tasks/"+incomingID, map[string]any{"parentID": projectID, "title": "Rejected edit"}, 409))
			unchanged := f.request(t, "GET", "/tasks/"+incomingID, nil, 200)
			if unchanged["parentID"] != incoming["parentID"] || unchanged["title"] != "Incoming task" {
				t.Fatalf("rejected move changed task: %v", unchanged)
			}
			children := f.request(t, "GET", "/tasks?parentID="+projectID, nil, 200)
			if children["total"] != float64(1) {
				t.Fatalf("completed project children=%v", children)
			}
			edited := f.request(t, "PATCH", "/tasks/"+existingID, map[string]any{"parentID": projectID, "title": "Edited child", "plannedDate": time.Now().UTC().Format(time.DateOnly)}, 200)
			if edited["parentID"] != projectID || edited["title"] != "Edited child" || edited["plannedDate"] == nil {
				t.Fatalf("existing child not editable: %v", edited)
			}
			f.request(t, "PATCH", "/tasks/"+existingID, map[string]any{"plannedAt": time.Now().UTC().Format(time.RFC3339)}, 200)
			f.request(t, "PATCH", "/tasks/"+existingID, map[string]any{"clearParentID": true}, 200)
			assertCompletedTaskReadOnly(t, f.request(t, "PATCH", "/tasks/"+existingID, map[string]any{"parentID": projectID}, 409))
			f.request(t, "POST", "/tasks/"+projectID+"/reopen", nil, 200)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Allowed child", "parentID": projectID}, 201)
			f.request(t, "PATCH", "/tasks/"+incomingID, map[string]any{"parentID": projectID}, 200)
		})
	}
}

func assertCompletedTaskReadOnly(t *testing.T, response map[string]any) {
	t.Helper()
	if response["code"] != "task_completed_readonly" || response["message"] != "Completed tasks are read-only. Reopen the task to make changes." {
		t.Fatalf("unexpected completed task error: %v", response)
	}
}
