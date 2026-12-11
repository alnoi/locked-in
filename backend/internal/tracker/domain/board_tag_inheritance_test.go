package domain

import (
	"slices"
	"testing"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func TestBoardTagExclusions(t *testing.T) {
	rootID, parentID, childID, leafID, first, second := uuid.New(), uuid.New(), uuid.New(), uuid.New(), uuid.New(), uuid.New()
	tests := []struct {
		name                   string
		excluded, own, leafOwn []uuid.UUID
		wantFirst              bool
	}{
		{name: "default_inheritance", wantFirst: true},
		{name: "exclude_parent", excluded: []uuid.UUID{first}},
		{name: "own_tag_readds_excluded", excluded: []uuid.UUID{first}, own: []uuid.UUID{first}, wantFirst: true},
		{name: "descendant_readds_excluded", excluded: []uuid.UUID{first}, leafOwn: []uuid.UUID{first}, wantFirst: true},
		{name: "unrelated_exclusion", excluded: []uuid.UUID{uuid.New()}, wantFirst: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			boards := []models.Board{{ID: rootID}, {ID: parentID, ParentID: &rootID, TagIDs: []uuid.UUID{first, second}}, {ID: childID, ParentID: &parentID, TagIDs: tt.own, ExcludedInheritedTagIDs: tt.excluded}, {ID: leafID, ParentID: &childID, TagIDs: tt.leafOwn}}
			selection, err := ResolveBoardSelection(leafID, boards)
			if err != nil {
				t.Fatal(err)
			}
			if slices.Contains(selection.TagIDs, first) != tt.wantFirst || !slices.Contains(selection.TagIDs, second) {
				t.Fatalf("selection=%+v", selection)
			}
			if selection.RootID == nil || *selection.RootID != rootID {
				t.Fatal("root changed")
			}
		})
	}
}
