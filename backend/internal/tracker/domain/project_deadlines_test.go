package domain

import (
	"testing"
	"time"

	"github.com/AlekSi/pointer"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func TestConstrainProjectDeadline(t *testing.T) {
	tests := []struct {
		name     string
		child    models.Task
		parent   models.Task
		wantDate *string
		wantAt   *time.Time
		wantMode models.ReminderMode
	}{
		{name: "missing_inherits_date", parent: models.Task{DeadlineDate: pointer.To("2026-12-10")}, wantDate: pointer.To("2026-12-10")},
		{name: "earlier_unchanged", child: models.Task{DeadlineDate: pointer.To("2026-12-05")}, parent: models.Task{DeadlineDate: pointer.To("2026-12-10")}, wantDate: pointer.To("2026-12-05")},
		{name: "equal_allowed", child: models.Task{DeadlineDate: pointer.To("2026-12-10")}, parent: models.Task{DeadlineDate: pointer.To("2026-12-10")}, wantDate: pointer.To("2026-12-10")},
		{name: "later_clamped", child: models.Task{DeadlineDate: pointer.To("2026-12-11")}, parent: models.Task{DeadlineDate: pointer.To("2026-12-10")}, wantDate: pointer.To("2026-12-10")},
		{name: "no_project_limit_preserves_child", child: models.Task{DeadlineDate: pointer.To("2026-12-11")}, wantDate: pointer.To("2026-12-11")},
		{name: "missing_inherits_instant", parent: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-10T18:00:00+03:00")}, wantAt: deadlineInstant(t, "2026-12-10T18:00:00+03:00")},
		{name: "equal_instant_allowed", child: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-10T15:00:00Z")}, parent: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-10T18:00:00+03:00")}, wantAt: deadlineInstant(t, "2026-12-10T15:00:00Z")},
		{name: "same_local_day_time_before_date", child: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-10T23:59:00+03:00")}, parent: models.Task{DeadlineDate: pointer.To("2026-12-10"), DeadlineTimeZone: "Europe/Moscow"}, wantAt: deadlineInstant(t, "2026-12-10T23:59:00+03:00")},
		{name: "next_local_midnight_is_later", child: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-11T00:00:00+03:00")}, parent: models.Task{DeadlineDate: pointer.To("2026-12-10"), DeadlineTimeZone: "Europe/Moscow"}, wantDate: pointer.To("2026-12-10")},
		{name: "date_end_after_exact_time", child: models.Task{DeadlineDate: pointer.To("2026-12-10")}, parent: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-10T18:00:00+03:00"), DeadlineTimeZone: "Europe/Moscow"}, wantAt: deadlineInstant(t, "2026-12-10T18:00:00+03:00")},
		{name: "alarm_loses_exact_time", child: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-11T18:00:00Z"), ReminderMode: models.ReminderModeAlarm}, parent: models.Task{DeadlineDate: pointer.To("2026-12-10")}, wantDate: pointer.To("2026-12-10"), wantMode: models.ReminderModeNotification},
		{name: "planned_alarm_keeps_exact_time", child: models.Task{DeadlineAt: deadlineInstant(t, "2026-12-11T18:00:00Z"), PlannedAt: deadlineInstant(t, "2026-12-09T12:00:00Z"), ReminderMode: models.ReminderModeAlarm}, parent: models.Task{DeadlineDate: pointer.To("2026-12-10")}, wantDate: pointer.To("2026-12-10"), wantMode: models.ReminderModeAlarm},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := ConstrainProjectDeadline(tt.child, tt.parent)
			if err != nil {
				t.Fatal(err)
			}
			if !sameDeadlineDate(got.DeadlineDate, tt.wantDate) || !sameDeadlineAt(got.DeadlineAt, tt.wantAt) || got.ReminderMode != tt.wantMode {
				t.Fatalf("got=%+v", got)
			}
			patch := ProjectDeadlineUpdate(tt.child, got)
			if patch != nil {
				applied, err := ApplyTaskUpdate(tt.child, patch)
				if err != nil {
					t.Fatal(err)
				}
				if !sameDeadlineDate(applied.DeadlineDate, got.DeadlineDate) || !sameDeadlineAt(applied.DeadlineAt, got.DeadlineAt) {
					t.Fatalf("patch=%+v", patch)
				}
			}
		})
	}
}

func deadlineInstant(t *testing.T, value string) *time.Time {
	t.Helper()
	parsed, err := time.Parse(time.RFC3339, value)
	if err != nil {
		t.Fatal(err)
	}
	return pointer.To(parsed)
}
