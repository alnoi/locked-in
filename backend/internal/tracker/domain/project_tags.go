package domain

import (
	"bytes"
	"slices"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func InheritProjectTags(tags, projectTags []uuid.UUID) []uuid.UUID {
	result := make([]uuid.UUID, 0, len(tags)+len(projectTags))
	for _, group := range [][]uuid.UUID{tags, projectTags} {
		for _, tagID := range group {
			if !slices.Contains(result, tagID) {
				result = append(result, tagID)
			}
		}
	}
	slices.SortFunc(result, func(left, right uuid.UUID) int { return bytes.Compare(left[:], right[:]) })
	return result
}

func ResolveOwnTaskTags(in models.TaskTagSelection) []uuid.UUID {
	if in.OwnTagIDs != nil {
		return InheritProjectTags(*in.OwnTagIDs, nil)
	}
	if in.RequestedTagIDs == nil {
		return InheritProjectTags(in.CurrentOwnTagIDs, nil)
	}
	result := make([]uuid.UUID, 0, len(*in.RequestedTagIDs))
	for _, tagID := range *in.RequestedTagIDs {
		if slices.Contains(in.CurrentOwnTagIDs, tagID) ||
			(!slices.Contains(in.CurrentInheritedTagIDs, tagID) && !slices.Contains(in.ParentTagIDs, tagID)) {
			result = append(result, tagID)
		}
	}
	return InheritProjectTags(result, nil)
}
