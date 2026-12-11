package local

import (
	"context"
	"time"

	identity "github.com/alnoi/locked-in/backend/internal/identity/models"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

type trackerUseCase interface {
	ApplyPlanning(context.Context, identity.Actor, models.ApplyPlanningIn) (models.PlanningResult, error)
	GetCalendarBlocks(context.Context, identity.Actor) (models.GetCalendarBlocksOut, error)
	CreateCalendarBlock(context.Context, identity.Actor, models.CreateCalendarBlockIn) (models.CalendarBlock, error)
	UpdateCalendarBlock(context.Context, identity.Actor, models.UpdateCalendarBlockIn) (models.CalendarBlock, error)
	DeleteCalendarBlock(context.Context, identity.Actor, uuid.UUID) error
	RestoreCalendarBlock(context.Context, identity.Actor, uuid.UUID) (models.CalendarBlock, error)
	SetCalendarBlockException(context.Context, identity.Actor, models.CalendarBlockExceptionInput) (models.CalendarBlock, error)
	DeleteCalendarBlockException(context.Context, identity.Actor, models.CalendarBlockExceptionFilters) (models.CalendarBlock, error)
	RecurrenceAction(context.Context, identity.Actor, uuid.UUID, string, *time.Time) (models.Task, error)
	GetCommentImage(context.Context, identity.Actor, models.GetCommentImageIn) (models.CommentImageData, error)
	GetTaskOrder(context.Context, identity.Actor) (models.TaskOrder, error)
	SetTaskOrder(context.Context, identity.Actor, *models.SetTaskOrderIn) (models.TaskOrder, error)
	RestoreComment(context.Context, identity.Actor, uuid.UUID) (models.Comment, error)
	RestoreTag(context.Context, identity.Actor, uuid.UUID) (models.Tag, error)
	RestoreList(context.Context, identity.Actor, uuid.UUID) (models.List, error)
	RestoreBoard(context.Context, identity.Actor, uuid.UUID) (models.Board, error)
	RestoreTask(context.Context, identity.Actor, uuid.UUID) (models.Task, error)
	GetBoards(context.Context, identity.Actor, models.GetBoardsFilters) (models.GetBoardsOut, error)
	GetBoard(context.Context, identity.Actor, uuid.UUID) (models.Board, error)
	CreateBoard(context.Context, identity.Actor, *models.CreateBoardIn) (models.Board, error)
	UpdateBoard(context.Context, identity.Actor, *models.UpdateBoardIn) (models.Board, error)
	DeleteBoard(context.Context, identity.Actor, uuid.UUID) error
	GetLists(context.Context, identity.Actor, models.GetListsFilters) (models.GetListsOut, error)
	GetList(context.Context, identity.Actor, uuid.UUID) (models.List, error)
	CreateList(context.Context, identity.Actor, *models.CreateListIn) (models.List, error)
	UpdateList(context.Context, identity.Actor, *models.UpdateListIn) (models.List, error)
	DeleteList(context.Context, identity.Actor, uuid.UUID) error
	GetTags(context.Context, identity.Actor, models.GetTagsFilters) (models.GetTagsOut, error)
	GetTag(context.Context, identity.Actor, uuid.UUID) (models.Tag, error)
	CreateTag(context.Context, identity.Actor, *models.CreateTagIn) (models.Tag, error)
	UpdateTag(context.Context, identity.Actor, *models.UpdateTagIn) (models.Tag, error)
	DeleteTag(context.Context, identity.Actor, uuid.UUID) error
	GetTasks(context.Context, identity.Actor, models.GetTasksFilters) (models.GetTasksOut, error)
	GetTask(context.Context, identity.Actor, uuid.UUID) (models.Task, error)
	CreateTask(context.Context, identity.Actor, *models.CreateTaskIn) (models.Task, error)
	UpdateTask(context.Context, identity.Actor, *models.UpdateTaskIn) (models.Task, error)
	DeleteTask(context.Context, identity.Actor, uuid.UUID) error
	GetComments(context.Context, identity.Actor, models.GetCommentsFilters) (models.GetCommentsOut, error)
	GetComment(context.Context, identity.Actor, uuid.UUID) (models.Comment, error)
	CreateComment(context.Context, identity.Actor, *models.CreateCommentIn) (models.Comment, error)
	UpdateComment(context.Context, identity.Actor, *models.UpdateCommentIn) (models.Comment, error)
	DeleteComment(context.Context, identity.Actor, uuid.UUID) error
	SetTaskCompleted(context.Context, identity.Actor, *models.SetTaskCompletedIn) (models.Task, error)
}
