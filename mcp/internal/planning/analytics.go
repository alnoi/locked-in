package planning

import (
	"context"
	api "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/mcp/internal/trackit"
	"time"
)

type DayStats struct {
	Date                   string         `json:"date"`
	Planned                int            `json:"planned"`
	Completed              int            `json:"completed"`
	PlannedEstimateMinutes int            `json:"plannedEstimateMinutes"`
	Unfinished             int            `json:"unfinished"`
	TagCounts              map[string]int `json:"tagCounts"`
}
type Analytics struct {
	User        api.UserOut   `json:"user"`
	Days        []DayStats    `json:"days"`
	Completed   []api.TaskOut `json:"completed"`
	Unfinished  []api.TaskOut `json:"unfinished"`
	Limitations []string      `json:"limitations"`
}

func Analyze(ctx context.Context, client *trackit.Client, period Range) (Analytics, error) {
	user, err := client.Me(ctx)
	if err != nil {
		return Analytics{}, err
	}
	from, to, err := Bounds(period, user.TimeZone)
	if err != nil {
		return Analytics{}, err
	}
	tasks, err := client.Tasks(ctx, api.GetTasksParams{})
	if err != nil {
		return Analytics{}, err
	}
	days := []DayStats{}
	indexes := map[string]int{}
	for day := from; day.Before(to); day = day.AddDate(0, 0, 1) {
		date := day.Format(time.DateOnly)
		indexes[date] = len(days)
		days = append(days, DayStats{Date: date, TagCounts: map[string]int{}})
	}
	out := Analytics{User: user, Days: days, Completed: []api.TaskOut{}, Unfinished: []api.TaskOut{}, Limitations: []string{"Actual working duration is not recorded. Do not equate time between creation and completion with effort.", "Planning is the current state, not a historical snapshot: previous reschedules are unknown.", "Do not infer causes, laziness, or habits from a single unfinished task. Ask for context.", "Tag counts can overlap because a task may have several tags."}}
	for _, task := range tasks {
		if task.IsProject || task.Recurrence != nil && task.Recurrence.Skipped {
			continue
		}
		if task.CompletedAt != nil && !task.CompletedAt.Before(from) && task.CompletedAt.Before(to) {
			date := task.CompletedAt.In(from.Location()).Format(time.DateOnly)
			out.Days[indexes[date]].Completed++
			out.Completed = append(out.Completed, task)
		}
		date := ""
		if task.PlannedDate != nil {
			date = *task.PlannedDate
		}
		if task.PlannedAt != nil {
			date = task.PlannedAt.In(from.Location()).Format(time.DateOnly)
		}
		if index, exists := indexes[date]; exists {
			out.Days[index].Planned++
			if task.DurationMinutes != nil {
				out.Days[index].PlannedEstimateMinutes += *task.DurationMinutes
			}
			for _, tag := range task.TagIDs {
				out.Days[index].TagCounts[tag.String()]++
			}
			if !task.Completed {
				out.Days[index].Unfinished++
				out.Unfinished = append(out.Unfinished, task)
			}
		}
	}
	return out, nil
}
