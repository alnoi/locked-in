package server

import (
	"context"
	"encoding/json"
	api "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/mcp/internal/planning"
)

func (s *Server) registerPlanningTools() {
	for _, definition := range []struct {
		name, description string
		preview           bool
	}{
		{"trackit_planning_preview", "Validate an explicit day/week plan without writing. Preserve existing tasks and calendar blocks. Each change needs current expectedUpdatedAt. Default no overlaps; allowOverlap=true permits at most two concurrent tasks only when user explicitly agreed. Return before/after for review.", true},
		{"trackit_planning_apply", "Atomically apply the explicitly requested plan. Check context and preview first; obtain approval for nontrivial/ambiguous changes. Only planning/duration changes, never list/status/deadline. Same updatedAt guards as preview; any conflict saves none. The before/after result can support a narrowly scoped undo.", false},
	} {
		preview := definition.preview
		s.add(definition.name, definition.description, apiSchema("ApplyPlanningIn"), preview, false, func(ctx context.Context, raw json.RawMessage) (any, error) {
			in, err := decode[api.ApplyPlanningIn](raw)
			if err != nil {
				return nil, err
			}
			in.Preview = &preview
			return planning.Apply(ctx, s.Client, in)
		})
	}
}
