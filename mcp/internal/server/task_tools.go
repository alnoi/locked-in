package server

import (
	"context"
	"encoding/json"
	api "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/mcp/internal/trackit"
	"github.com/google/uuid"
	"time"
)

func (s *Server) registerTaskTools() {
	createSchema := apiSchema("CreateTaskIn")
	createSchema["required"] = []string{"title", "id"}
	s.add("trackit_task_create", "Create a task or project only when requested. id is a stable UUID: reuse it for retries to avoid duplicates. description stores URLs, notes use separate note tools. Projects cannot be scheduled; completed tasks are read-only.", createSchema, false, true, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[api.CreateTaskIn](raw)
		if err != nil || in.ID == nil {
			return nil, errInput
		}
		return trackit.Decode[api.TaskOut](s.Client.API.CreateTask(ctx, in))
	})
	patchSchema := apiSchema("UpdateTaskIn")
	s.add("trackit_task_update", "Patch only explicitly requested fields. Read task first and pass its updatedAt. Never move list/project or alter deadline while merely planning. Null/omitted fields preserve values: use documented clear flags to remove them.", object(map[string]any{"id": identifier(), "expectedUpdatedAt": map[string]any{"type": "string", "format": "date-time"}, "patch": patchSchema}, "id", "expectedUpdatedAt", "patch"), false, false, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[struct {
			ID                uuid.UUID        `json:"id"`
			ExpectedUpdatedAt time.Time        `json:"expectedUpdatedAt"`
			Patch             api.UpdateTaskIn `json:"patch"`
		}](raw)
		if err != nil || in.ExpectedUpdatedAt.IsZero() {
			return nil, errInput
		}
		in.Patch.ExpectedUpdatedAt = &in.ExpectedUpdatedAt
		return trackit.Decode[api.TaskOut](s.Client.API.UpdateTask(ctx, in.ID, in.Patch))
	})
	s.add("trackit_task_complete", "Complete the explicitly requested task. Completing a recurring task may produce its next occurrence.", object(map[string]any{"id": identifier()}, "id"), false, true, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[idInput](raw)
		if err != nil {
			return nil, err
		}
		return trackit.Decode[api.TaskOut](s.Client.API.CompleteTask(ctx, in.ID, api.CompleteTaskJSONRequestBody{}))
	})
	s.add("trackit_task_reopen", "Return a completed task to work only when requested. Existing planning is preserved.", object(map[string]any{"id": identifier()}, "id"), false, true, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[idInput](raw)
		if err != nil {
			return nil, err
		}
		return trackit.Decode[api.TaskOut](s.Client.API.ReopenTask(ctx, in.ID))
	})
	s.add("trackit_task_delete", "Soft-delete exactly the requested task/project. For recurring series clarify occurrence versus future tasks; do not guess.", object(map[string]any{"id": identifier()}, "id"), false, true, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[idInput](raw)
		if err != nil {
			return nil, err
		}
		_, err = trackit.Decode[any](s.Client.API.DeleteTask(ctx, in.ID))
		return map[string]bool{"deleted": err == nil}, err
	})
	s.add("trackit_recurrence", "Apply an explicit recurrence action to the selected occurrence/series. Clarify stop, skip, deleteFuture and series-wide effects before acting.", object(map[string]any{"id": identifier(), "action": apiSchema("RecurrenceActionIn")}, "id", "action"), false, false, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[struct {
			ID     uuid.UUID              `json:"id"`
			Action api.RecurrenceActionIn `json:"action"`
		}](raw)
		if err != nil {
			return nil, err
		}
		return trackit.Decode[api.TaskOut](s.Client.API.TaskRecurrenceAction(ctx, in.ID, in.Action))
	})
	s.add("trackit_note_create", "Add a note to the requested task/project. Up to five attachments of 5 MiB each; image/file data is base64 as in the API. Do not copy unrelated local files.", apiSchema("CreateCommentIn"), false, false, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[api.CreateCommentIn](raw)
		if err != nil {
			return nil, err
		}
		return trackit.Decode[api.CommentOut](s.Client.API.CreateComment(ctx, in))
	})
	s.add("trackit_note_update", "Edit only the requested note. Preserve unrelated text and attachment IDs; completed tasks are read-only.", object(map[string]any{"id": identifier(), "patch": apiSchema("UpdateCommentIn")}, "id", "patch"), false, false, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[struct {
			ID    uuid.UUID           `json:"id"`
			Patch api.UpdateCommentIn `json:"patch"`
		}](raw)
		if err != nil {
			return nil, err
		}
		return trackit.Decode[api.CommentOut](s.Client.API.UpdateComment(ctx, in.ID, in.Patch))
	})
	s.add("trackit_note_delete", "Delete only the explicitly requested note.", object(map[string]any{"id": identifier()}, "id"), false, true, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[idInput](raw)
		if err != nil {
			return nil, err
		}
		_, err = trackit.Decode[any](s.Client.API.DeleteComment(ctx, in.ID))
		return map[string]bool{"deleted": err == nil}, err
	})
}
