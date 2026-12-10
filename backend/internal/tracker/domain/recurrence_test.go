package domain_test

import (
	"testing"
	"time"

	"github.com/alnoi/locked-in/backend/internal/tracker/domain"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func TestRecurrenceDates(t *testing.T) {
	tests := []struct {
		name, start, frequency string
		interval, index        int
		days                   []int
		expected               string
	}{
		{"daily", "2026-12-10", "day", 3, 2, nil, "2026-12-16"},
		{"weekly_first_week", "2026-12-10", "week", 2, 1, []int{1, 5}, "2026-12-11"},
		{"weekly_interval", "2026-12-10", "week", 2, 2, []int{1, 5}, "2026-12-21"},
		{"month_clamp", "2026-01-31", "month", 1, 1, nil, "2026-02-28"},
		{"month_original_day", "2026-01-31", "month", 1, 2, nil, "2026-03-31"},
		{"year_clamp", "2028-02-29", "year", 1, 1, nil, "2029-02-28"},
		{"year_leap", "2028-02-29", "year", 1, 4, nil, "2032-02-29"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			rule := models.RecurrenceRule{ID: uuid.New(), Mode: "schedule", Frequency: test.frequency, Interval: test.interval, StartDate: test.start, TimeZone: "UTC", Weekdays: test.days}
			if got := domain.RecurrenceDate(rule, test.index); got != test.expected {
				t.Fatalf("got %s want %s", got, test.expected)
			}
		})
	}
}
func TestRecurrencePreservesLocalClock(t *testing.T) {
	zone, err := time.LoadLocation("Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	start := time.Date(2026, 3, 28, 10, 15, 0, 0, zone)
	rule := models.RecurrenceRule{ID: uuid.New(), Mode: "schedule", Frequency: "day", Interval: 1, StartDate: "2026-03-28", TimeZone: "Europe/Berlin"}
	task := domain.RecurrenceTask(models.Task{PlannedAt: &start}, rule, "2026-03-29")
	if task.PlannedAt.In(zone).Hour() != 10 || task.PlannedAt.In(zone).Minute() != 15 || task.PlannedAt.Sub(start) != 23*time.Hour {
		t.Fatal("daily recurrence drifted across DST")
	}
}
func TestCompletionRuleUsesCompletionDate(t *testing.T) {
	rule := models.RecurrenceRule{ID: uuid.New(), Mode: "completion", Frequency: "month", Interval: 1, StartDate: "2025-01-01", TimeZone: "UTC"}
	got := domain.CompletionRecurrenceDate(rule, time.Date(2026, 1, 31, 16, 30, 0, 0, time.UTC))
	if got != "2026-02-28" {
		t.Fatal(got)
	}
}
