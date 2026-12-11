package server

import (
	"context"
	"encoding/json"
	"github.com/alnoi/locked-in/mcp/internal/memory"
)

func (s *Server) registerMemoryTools() {
	s.add("trackit_memory_read", "Read compact private preferences for this exact server/account: routines, user-stated tag priorities, evidenced effort estimates and a few lessons. Local only, not a journal; never store tokens or task dumps.", object(map[string]any{}), true, true, func(ctx context.Context, raw json.RawMessage) (any, error) {
		if _, err := decode[struct{}](raw); err != nil {
			return nil, err
		}
		user, err := s.Client.Me(ctx)
		if err != nil {
			return nil, err
		}
		return s.Memory.Read(s.Client.Source, user.Id.String())
	})
	profileSchema := object(map[string]any{
		"preferences": text(), "routines": array(text()), "tagPriorities": map[string]any{"type": "object", "additionalProperties": map[string]any{"type": "integer", "minimum": 1, "maximum": 5}},
		"estimates": array(object(map[string]any{"kind": text(), "minutes": map[string]any{"type": "integer"}, "samples": map[string]any{"type": "integer"}, "evidence": text()}, "kind", "minutes", "samples", "evidence")), "lessons": array(text()),
	}, "preferences", "routines", "tagPriorities", "estimates", "lessons")
	s.add("trackit_memory_update", "Replace the compact private profile, preserving still-valid facts. expectedRevision prevents stale overwrites. Store only user-stated or confirmed patterns, never infer actual duration from completion timestamps. Larger numbers mean higher tag priority (1–5). No logs, secrets or full task contents.", object(map[string]any{"expectedRevision": map[string]any{"type": "integer"}, "profile": profileSchema}, "expectedRevision", "profile"), false, false, func(ctx context.Context, raw json.RawMessage) (any, error) {
		in, err := decode[struct {
			ExpectedRevision int            `json:"expectedRevision"`
			Profile          memory.Profile `json:"profile"`
		}](raw)
		if err != nil {
			return nil, err
		}
		user, err := s.Client.Me(ctx)
		if err != nil {
			return nil, err
		}
		return s.Memory.Update(s.Client.Source, user.Id.String(), in.Profile, in.ExpectedRevision)
	})
}
