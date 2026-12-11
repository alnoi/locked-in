package server

import (
	"context"
	"encoding/json"
	api "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/mcp/internal/memory"
	"github.com/alnoi/locked-in/mcp/internal/trackit"
	"github.com/google/uuid"
	"github.com/modelcontextprotocol/go-sdk/mcp"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestMCPProtocolAndTaskTools(t *testing.T) {
	id, userID := uuid.New(), uuid.New()
	updated := time.Date(2026, 12, 12, 12, 0, 0, 0, time.UTC)
	task := api.TaskOut{Id: id, Title: "Initial", UpdatedAt: updated, TagIDs: []uuid.UUID{}, OwnTagIDs: []uuid.UUID{}}
	var calls atomic.Int64
	remote := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer "+strings.Repeat("a", 43) {
			t.Error("missing account token")
			w.WriteHeader(401)
			return
		}
		calls.Add(1)
		w.Header().Set("Content-Type", "application/json")
		switch {
		case r.URL.Path == "/api/v1/me":
			json.NewEncoder(w).Encode(api.UserOut{Id: userID, Username: "tester", TimeZone: "UTC"})
		case r.URL.Path == "/api/v1/tasks/"+id.String() && r.Method == "GET":
			json.NewEncoder(w).Encode(task)
		case r.URL.Path == "/api/v1/tasks/"+id.String() && r.Method == "PATCH":
			var in api.UpdateTaskIn
			if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
				t.Error(err)
			}
			if in.Title == nil || in.ExpectedUpdatedAt == nil || !in.ExpectedUpdatedAt.Equal(updated) {
				t.Error("lost partial edit or version")
			}
			if in.ListID != nil || in.ParentID != nil || in.PlannedAt != nil {
				t.Error("unrequested move")
			}
			task.Title = *in.Title
			json.NewEncoder(w).Encode(task)
		case r.URL.Path == "/api/v1/tasks":
			json.NewEncoder(w).Encode(api.GetTasksOut{Items: []api.TaskOut{task}, Total: 1})
		default:
			w.WriteHeader(404)
		}
	}))
	defer remote.Close()
	client, err := trackit.New(remote.URL, strings.Repeat("a", 43))
	if err != nil {
		t.Fatal(err)
	}
	service := New(client, &memory.Store{Directory: t.TempDir()})
	serverTransport, clientTransport := mcp.NewInMemoryTransports()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	connection, err := service.MCP.Connect(ctx, serverTransport, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer connection.Close()
	consumer := mcp.NewClient(&mcp.Implementation{Name: "test", Version: "1"}, nil)
	session, err := consumer.Connect(ctx, clientTransport, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer session.Close()
	tools, err := session.ListTools(ctx, nil)
	if err != nil {
		t.Fatal(err)
	}
	if len(tools.Tools) < 15 {
		t.Fatalf("missing tools: %d", len(tools.Tools))
	}
	tests := []struct {
		name      string
		tool      string
		args      map[string]any
		wantError bool
	}{
		{name: "read_task", tool: "trackit_task", args: map[string]any{"id": id.String()}},
		{name: "reject_missing_required_id", tool: "trackit_task", args: map[string]any{}, wantError: true},
		{name: "reject_unknown_field", tool: "trackit_task", args: map[string]any{"id": id.String(), "admin": true}, wantError: true},
		{name: "partial_update", tool: "trackit_task_update", args: map[string]any{"id": id.String(), "expectedUpdatedAt": updated.Format(time.RFC3339Nano), "patch": map[string]any{"title": "Changed"}}},
		{name: "reject_update_without_version", tool: "trackit_task_update", args: map[string]any{"id": id.String(), "patch": map[string]any{"title": "Wrong"}}, wantError: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			before := calls.Load()
			result, err := session.CallTool(ctx, &mcp.CallToolParams{Name: tt.tool, Arguments: tt.args})
			if err != nil {
				t.Fatal(err)
			}
			if result.IsError != tt.wantError {
				t.Fatalf("result=%+v", result)
			}
			if tt.wantError && calls.Load() != before {
				t.Fatal("invalid tool input reached the API")
			}
		})
	}
}
