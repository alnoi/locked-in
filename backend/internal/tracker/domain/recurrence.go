package domain

import (
	"sort"
	"time"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func RecurrenceDate(rule models.RecurrenceRule, index int) string {
	anchor, _ := time.Parse("2006-01-02", rule.StartDate)
	if index == 0 {
		return rule.StartDate
	}
	var date time.Time
	switch rule.Frequency {
	case "day":
		date = anchor.AddDate(0, 0, index*rule.Interval)
	case "week":
		days := append([]int(nil), rule.Weekdays...)
		sort.Ints(days)
		if len(days) == 0 {
			return anchor.AddDate(0, 0, index*rule.Interval*7).Format("2006-01-02")
		}
		weekday := (int(anchor.Weekday())+6)%7 + 1
		first := []int{}
		for _, day := range days {
			if day > weekday {
				first = append(first, day)
			}
		}
		monday := anchor.AddDate(0, 0, 1-weekday)
		if index <= len(first) {
			date = monday.AddDate(0, 0, first[index-1]-1)
		} else {
			n := index - len(first) - 1
			week := (n/len(days) + 1) * rule.Interval
			date = monday.AddDate(0, 0, week*7+days[n%len(days)]-1)
		}
	case "month":
		date = clampedMonth(anchor, index*rule.Interval)
	case "year":
		date = clampedMonth(anchor, index*rule.Interval*12)
	}
	return date.Format("2006-01-02")
}
func CompletionRecurrenceDate(rule models.RecurrenceRule, completed time.Time) string {
	location, _ := time.LoadLocation(rule.TimeZone)
	local := completed.In(location)
	switch rule.Frequency {
	case "day":
		local = local.AddDate(0, 0, rule.Interval)
	case "week":
		local = local.AddDate(0, 0, rule.Interval*7)
	case "month":
		local = clampedMonth(local, rule.Interval)
	case "year":
		local = clampedMonth(local, rule.Interval*12)
	}
	return local.Format("2006-01-02")
}
func RecurrenceAllows(rule models.RecurrenceRule, index int, date string) bool {
	return (rule.Count == nil || index < *rule.Count) && (rule.EndDate == nil || date <= *rule.EndDate)
}
func RecurrenceTask(template models.Task, rule models.RecurrenceRule, date string) models.CreateTaskIn {
	location, _ := time.LoadLocation(rule.TimeZone)
	anchor, _ := time.Parse("2006-01-02", rule.StartDate)
	target, _ := time.Parse("2006-01-02", date)
	days := int(target.Sub(anchor).Hours() / 24)
	shift := func(value *time.Time) *time.Time {
		if value == nil {
			return nil
		}
		result := value.In(location).AddDate(0, 0, days)
		return &result
	}
	var due *string
	if template.DeadlineDate != nil {
		value, _ := time.Parse("2006-01-02", *template.DeadlineDate)
		text := value.AddDate(0, 0, days).Format("2006-01-02")
		due = &text
	}
	var plannedDate *string
	if template.PlannedDate != nil {
		value, _ := time.Parse("2006-01-02", *template.PlannedDate)
		text := value.AddDate(0, 0, days).Format("2006-01-02")
		plannedDate = &text
	}
	own := append([]uuid.UUID(nil), template.OwnTagIDs...)
	return models.CreateTaskIn{Title: template.Title, Description: template.Description, ListID: template.ListID, ParentID: template.ParentID,
		DeadlineDate: due, DeadlineAt: shift(template.DeadlineAt), PlannedDate: plannedDate, PlannedAt: shift(template.PlannedAt), DurationMinutes: template.DurationMinutes,
		ReminderMode: template.ReminderMode, ReminderMinutesBefore: template.ReminderMinutesBefore, TagIDs: own, OwnTagIDs: &own}
}
func clampedMonth(date time.Time, months int) time.Time {
	first := time.Date(date.Year(), date.Month()+time.Month(months), 1, date.Hour(), date.Minute(), date.Second(), date.Nanosecond(), date.Location())
	last := first.AddDate(0, 1, -1).Day()
	day := date.Day()
	if day > last {
		day = last
	}
	return first.AddDate(0, 0, day-1)
}

func NormalizeRecurrenceRule(rule models.RecurrenceRule) models.RecurrenceRule {
	if rule.Mode != "schedule" || rule.Frequency != "week" {
		return rule
	}
	anchor, _ := time.Parse("2006-01-02", rule.StartDate)
	weekday := (int(anchor.Weekday())+6)%7 + 1
	for _, day := range rule.Weekdays {
		if day == weekday {
			return rule
		}
	}
	rule.StartDate = RecurrenceDate(rule, 1)
	return rule
}
