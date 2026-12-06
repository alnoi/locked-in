package domain

import (
	"slices"
	"testing"

	"github.com/AlekSi/pointer"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func TestResolveOwnTaskTags(t *testing.T) {
	project, own, next := uuid.New(), uuid.New(), uuid.New()
	tests := []struct {
		name string
		in   models.TaskTagSelection
		want []uuid.UUID
	}{
		{name: "explicit_overlap_stays_owned", in: models.TaskTagSelection{OwnTagIDs: pointer.To([]uuid.UUID{own, project}), ParentTagIDs: []uuid.UUID{project}}, want: []uuid.UUID{own, project}},
		{name: "explicit_empty_keeps_only_inherited", in: models.TaskTagSelection{OwnTagIDs: pointer.To([]uuid.UUID{}), RequestedTagIDs: pointer.To([]uuid.UUID{project}), ParentTagIDs: []uuid.UUID{project}}, want: []uuid.UUID{}},
		{name: "legacy_move_drops_old_inherited", in: models.TaskTagSelection{CurrentOwnTagIDs: []uuid.UUID{own}, CurrentInheritedTagIDs: []uuid.UUID{project, own}, RequestedTagIDs: pointer.To([]uuid.UUID{project, own}), ParentTagIDs: []uuid.UUID{next}}, want: []uuid.UUID{own}},
		{name: "omitted_tags_preserve_owned_overlap", in: models.TaskTagSelection{CurrentOwnTagIDs: []uuid.UUID{own, project}, ParentTagIDs: []uuid.UUID{next}}, want: []uuid.UUID{own, project}},
		{name: "legacy_create_copies_project_dynamically", in: models.TaskTagSelection{RequestedTagIDs: pointer.To([]uuid.UUID{project, own}), ParentTagIDs: []uuid.UUID{project}}, want: []uuid.UUID{own}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := ResolveOwnTaskTags(tt.in)
			if !slices.Equal(got, InheritProjectTags(tt.want, nil)) {
				t.Fatalf("own tags=%v want=%v", got, tt.want)
			}
		})
	}
}
