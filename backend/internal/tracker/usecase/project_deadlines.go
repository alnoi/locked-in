package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func (u *UseCase) constrainProjectChildren(ctx context.Context, scope *uuid.UUID, parent models.Task) error {
	if parent.ParentID != nil || parent.DeadlineDate == nil && parent.DeadlineAt == nil {
		return nil
	}
	children, err := u.dependencies.Tasks.GetTasks(ctx, models.GetTasksFilters{Scope: scope, ParentID: &parent.ID})
	if err != nil {
		return err
	}
	for _, child := range children {
		if child.Completed {
			continue
		}
		constrained, err := domain.ConstrainProjectDeadline(child, parent)
		if err != nil {
			return err
		}
		if patch := domain.ProjectDeadlineUpdate(child, constrained); patch != nil {
			if _, err := u.dependencies.Tasks.UpdateTask(ctx, scope, patch); err != nil {
				return err
			}
		}
	}
	return nil
}
