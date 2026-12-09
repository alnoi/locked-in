package tracker_test

import (
	"context"
	"os"
	"sort"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"

	"github.com/google/uuid"
)

func recurrenceRule(mode string, count int) map[string]any {
	return map[string]any{"id": uuid.NewString(), "mode": mode, "frequency": "day", "interval": 1, "startDate": time.Now().UTC().Format("2006-01-02"), "timeZone": "UTC", "count": count}
}
func recurrenceTasks(t *testing.T, f *fixture) []map[string]any {
	t.Helper()
	body := f.request(t, "GET", "/tasks", nil, 200)
	values := body["items"].([]any)
	out := make([]map[string]any, 0, len(values))
	for _, value := range values {
		out = append(out, value.(map[string]any))
	}
	sort.Slice(out, func(i, j int) bool { return occurrenceIndex(out[i]) < occurrenceIndex(out[j]) })
	return out
}
func occurrenceIndex(task map[string]any) int {
	if rec, ok := task["recurrence"].(map[string]any); ok {
		return int(rec["index"].(float64))
	}
	return -1
}
func TestRecurrenceSchedule(t *testing.T) {
	f := newTagFixture(t)
	rule := recurrenceRule("schedule", 4)
	root := f.request(t, "POST", "/tasks", map[string]any{"title": "Daily", "recurrence": rule, "plannedAt": time.Now().UTC().Truncate(time.Hour).Format(time.RFC3339)}, 201)
	rootID := root["id"].(string)
	items := recurrenceTasks(t, f)
	if len(items) != 4 {
		t.Fatalf("generated=%d", len(items))
	}
	ids := map[any]bool{}
	for _, task := range items {
		if ids[task["id"]] {
			t.Fatal("duplicate occurrence")
		}
		ids[task["id"]] = true
		if task["recurrence"] == nil {
			t.Fatal("missing metadata")
		}
	}
	if len(recurrenceTasks(t, f)) != 4 {
		t.Fatal("refresh duplicated occurrences")
	}
	chosen := items[1]["id"].(string)
	f.request(t, "PATCH", "/tasks/"+chosen, map[string]any{"title": "Only this"}, 200)
	items = recurrenceTasks(t, f)
	if items[0]["title"] != "Daily" || items[1]["title"] != "Only this" || items[2]["title"] != "Daily" {
		t.Fatal("single edit changed series")
	}
	f.request(t, "POST", "/tasks/"+rootID+"/complete", nil, 200)
	futureRule := recurrenceRule("schedule", 3)
	futureRule["startDate"] = items[1]["recurrence"].(map[string]any)["date"]
	f.request(t, "PATCH", "/tasks/"+chosen, map[string]any{"title": "Future", "recurrenceScope": "future", "recurrence": futureRule}, 200)
	items = recurrenceTasks(t, f)
	if len(items) != 4 {
		t.Fatalf("split count=%d", len(items))
	}
	history := f.request(t, "GET", "/tasks/"+rootID, nil, 200)
	if history["title"] != "Daily" || history["completed"] != true {
		t.Fatal("history changed")
	}
	future := 0
	for _, task := range items {
		if task["title"] == "Future" {
			future++
		}
	}
	if future != 3 {
		t.Fatal("future edit did not propagate")
	}
	f.request(t, "POST", "/tasks/"+chosen+"/recurrence-action", map[string]any{"action": "deleteFuture"}, 200)
	items = recurrenceTasks(t, f)
	if len(items) != 1 || items[0]["id"] != rootID {
		t.Fatal("series deletion erased history or retained future")
	}
}
func TestCompletionRecurrenceAndUndo(t *testing.T) {
	f := newTagFixture(t)
	rule := recurrenceRule("completion", 3)
	rule["interval"] = 7
	root := f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Clean", "recurrence": rule}, 201)
	id := root["id"].(string)
	if len(recurrenceTasks(t, f)) != 1 {
		t.Fatal("completion rule created future too early")
	}
	completedAt := time.Now().UTC().AddDate(0, 0, -2)
	done := f.request(t, "POST", "/tasks/"+id+"/complete", map[string]any{"completedAt": completedAt.Format(time.RFC3339)}, 200)
	if done["recurrence"].(map[string]any)["completedAt"] == nil {
		t.Fatal("completion timestamp missing")
	}
	items := recurrenceTasks(t, f)
	if len(items) != 2 {
		t.Fatal("next occurrence missing")
	}
	next := items[1]
	nextID := next["id"]
	if next["recurrence"].(map[string]any)["date"] != completedAt.AddDate(0, 0, 7).Format("2006-01-02") {
		t.Fatal("offline completion date drifted")
	}
	f.request(t, "POST", "/tasks/"+id+"/complete", nil, 200)
	if len(recurrenceTasks(t, f)) != 2 {
		t.Fatal("duplicate completion created extra task")
	}
	f.request(t, "POST", "/tasks/"+id+"/reopen", nil, 200)
	if len(recurrenceTasks(t, f)) != 1 {
		t.Fatal("reopen retained untouched successor")
	}
	f.request(t, "POST", "/tasks/"+id+"/complete", nil, 200)
	items = recurrenceTasks(t, f)
	if len(items) != 2 || items[1]["id"] != nextID {
		t.Fatal("redo did not restore stable successor")
	}
}
func TestRecurrenceSkipStopAndIsolation(t *testing.T) {
	f := newTagFixture(t)
	rule := recurrenceRule("schedule", 3)
	root := f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Repeat", "recurrence": rule}, 201)
	id := root["id"].(string)
	skipped := f.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": "skip"}, 200)
	if skipped["recurrence"].(map[string]any)["skipped"] != true || skipped["completed"] == true {
		t.Fatal("skip became completion")
	}
	f.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": "unskip"}, 200)
	if len(recurrenceTasks(t, f)) != 3 {
		t.Fatal("skip changed fixed series size")
	}
	registered := f.request(t, "POST", "/auth/register", map[string]any{"username": "recurrence_other", "password": "recurrence-test-password"}, 201)
	other := *f
	other.accessToken = registered["accessToken"].(string)
	other.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": "skip"}, 404)
	other.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Stolen rule", "recurrence": rule}, 409)
	if len(recurrenceTasks(t, &other)) != 0 {
		t.Fatal("foreign series left a task")
	}
	f.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": "stop"}, 200)
	items := recurrenceTasks(t, f)
	if len(items) != 1 || items[0]["recurrence"] != nil {
		t.Fatal("stopping series did not preserve ordinary task")
	}
}
func TestDeletedOccurrenceDoesNotReturn(t *testing.T) {
	f := newTagFixture(t)
	root := f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Repeat", "recurrence": recurrenceRule("schedule", 3)}, 201)
	items := recurrenceTasks(t, f)
	id := items[1]["id"].(string)
	f.request(t, "DELETE", "/tasks/"+id, nil, 204)
	for range 2 {
		items = recurrenceTasks(t, f)
		if len(items) != 2 {
			t.Fatal("deleted occurrence regenerated")
		}
	}
	f.request(t, "GET", "/tasks/"+root["id"].(string), nil, 200)
}

func TestRecurrenceLimitsAndValidation(t *testing.T) {
	f := newTagFixture(t)
	for _, change := range []map[string]any{
		{"interval": 0}, {"interval": 100}, {"mode": "unknown"}, {"frequency": "hour"}, {"timeZone": "Wrong/Zone"},
		{"startDate": "2026-02-30"}, {"count": 0}, {"count": 10001}, {"frequency": "week", "weekdays": []int{}},
		{"frequency": "week", "weekdays": []int{1, 1}}, {"endDate": "2000-01-01"},
	} {
		rule := recurrenceRule("schedule", 3)
		for key, value := range change {
			rule[key] = value
		}
		f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Invalid", "recurrence": rule}, 400)
	}
	if len(recurrenceTasks(t, f)) != 0 {
		t.Fatal("invalid recurrence left records")
	}
	rule := recurrenceRule("schedule", 1)
	f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Only once", "recurrence": rule}, 201)
	if len(recurrenceTasks(t, f)) != 1 {
		t.Fatal("count=1 generated more occurrences")
	}
	rule = recurrenceRule("schedule", 3)
	delete(rule, "count")
	rule["endDate"] = time.Now().UTC().AddDate(0, 0, 2).Format("2006-01-02")
	f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "End date", "recurrence": rule}, 201)
	if len(recurrenceTasks(t, f)) != 4 {
		t.Fatal("end date is not inclusive")
	}
	f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Project", "isProject": true, "recurrence": recurrenceRule("schedule", 2)}, 400)
}
func TestRecurrenceProjectDeadlineAndResume(t *testing.T) {
	f := newTagFixture(t)
	start := time.Now().UTC()
	end := start.AddDate(0, 0, 2).Format("2006-01-02")
	project := f.request(t, "POST", "/tasks", map[string]any{"title": "Project", "isProject": true, "deadlineDate": end}, 201)
	projectID := project["id"].(string)
	tag := f.request(t, "POST", "/tags", map[string]any{"name": "Inherited"}, 201)["id"].(string)
	f.request(t, "PATCH", "/tasks/"+projectID, map[string]any{"ownTagIDs": []string{tag}}, 200)
	f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Daily", "parentID": projectID, "recurrence": recurrenceRule("schedule", 5)}, 201)
	check := func(expected int) {
		t.Helper()
		n := 0
		for _, task := range recurrenceTasks(t, f) {
			if task["recurrence"] == nil {
				continue
			}
			n++
			if task["deadlineDate"].(string) > end {
				t.Fatal("child deadline exceeded project")
			}
			assertTagIDs(t, task, "tagIDs", []string{tag})
		}
		if n != expected {
			t.Fatalf("occurrences=%d expected=%d", n, expected)
		}
	}
	check(3)
	end = start.AddDate(0, 0, 4).Format("2006-01-02")
	f.request(t, "PATCH", "/tasks/"+projectID, map[string]any{"deadlineDate": end}, 200)
	check(5)
}
func TestRecurrenceDeleteRestoreCompletion(t *testing.T) {
	f := newTagFixture(t)
	root := f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Repeat", "recurrence": recurrenceRule("completion", 3)}, 201)
	id := root["id"].(string)
	f.request(t, "DELETE", "/tasks/"+id, nil, 204)
	items := recurrenceTasks(t, f)
	if len(items) != 1 || occurrenceIndex(items[0]) != 1 {
		t.Fatal("deleting occurrence did not advance completion series")
	}
	f.request(t, "POST", "/tasks/"+id+"/restore", nil, 200)
	items = recurrenceTasks(t, f)
	if len(items) != 1 || items[0]["id"] != id {
		t.Fatal("restore retained untouched successor")
	}
	f.request(t, "POST", "/tasks/"+id+"/recurrence-action", map[string]any{"action": "skip"}, 200)
	f.request(t, "POST", "/tasks/"+id+"/complete", nil, 200)
	done := f.request(t, "GET", "/tasks/"+id, nil, 200)
	if done["recurrence"].(map[string]any)["skipped"] == true {
		t.Fatal("completed task retained skipped flag")
	}
	if len(recurrenceTasks(t, f)) != 2 {
		t.Fatal("skip then complete duplicated successor")
	}
}
func TestRecurrenceMigrationLifecycle(t *testing.T) {
	f := newTagFixture(t)
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "Survives recurrence rollback"}, 201)
	config, err := pgxpool.ParseConfig(os.Getenv("TEST_DATABASE_URL"))
	if err != nil {
		t.Fatal(err)
	}
	config.ConnConfig.RuntimeParams["search_path"] = f.settings.Postgres.Schema
	pool, err := pgxpool.NewWithConfig(context.Background(), config)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	database := stdlib.OpenDBFromPool(pool)
	defer database.Close()
	provider, err := goose.NewProvider(goose.DialectPostgres, database, os.DirFS(f.settings.MigrationsPath))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := provider.DownTo(context.Background(), 25); err != nil {
		t.Fatal(err)
	}
	if _, err := provider.Up(context.Background()); err != nil {
		t.Fatal(err)
	}
	f.request(t, "GET", "/tasks/"+task["id"].(string), nil, 200)
	f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "New series after migration", "recurrence": recurrenceRule("schedule", 2)}, 201)
	if len(recurrenceTasks(t, f)) != 3 {
		t.Fatal("reapplied migrations are unusable")
	}
}

func TestRecurrenceDeleteFutureUndoPreservesExceptions(t *testing.T) {
	f := newTagFixture(t)
	root := f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Repeat", "recurrence": recurrenceRule("schedule", 4)}, 201)
	items := recurrenceTasks(t, f)
	selected := items[1]["id"].(string)
	exception := items[2]["id"].(string)
	removed := items[3]["id"].(string)
	f.request(t, "PATCH", "/tasks/"+exception, map[string]any{"title": "Keep exception"}, 200)
	f.request(t, "DELETE", "/tasks/"+removed, nil, 204)
	f.request(t, "POST", "/tasks/"+selected+"/recurrence-action", map[string]any{"action": "deleteFuture"}, 200)
	if len(recurrenceTasks(t, f)) != 1 {
		t.Fatal("future not removed")
	}
	for range 2 {
		f.request(t, "POST", "/tasks/"+selected+"/recurrence-action", map[string]any{"action": "restoreFuture"}, 200)
	}
	items = recurrenceTasks(t, f)
	if len(items) != 3 {
		t.Fatal("restore lost tasks or resurrected individually deleted occurrence")
	}
	task := f.request(t, "GET", "/tasks/"+exception, nil, 200)
	if task["title"] != "Keep exception" {
		t.Fatal("undo lost exception")
	}
	f.request(t, "GET", "/tasks/"+root["id"].(string), nil, 200)
}

func TestRecurrenceWeeklyStartsOnSelectedWeekday(t *testing.T) {
	f := newTagFixture(t)
	rule := recurrenceRule("schedule", 2)
	rule["frequency"] = "week"
	rule["weekdays"] = []int{1}
	rule["startDate"] = "2026-12-09"
	root := f.request(t, "POST", "/tasks", map[string]any{"title": "Monday only", "plannedAt": "2026-12-09T10:00:00Z", "recurrence": rule}, 201)
	planned, err := time.Parse(time.RFC3339, root["plannedAt"].(string))
	if err != nil {
		t.Fatal(err)
	}
	if root["recurrence"].(map[string]any)["date"] != "2026-12-14" || !planned.Equal(time.Date(2026, 12, 14, 10, 0, 0, 0, time.UTC)) {
		t.Fatalf("root weekday mismatch: %v", root)
	}
	items := recurrenceTasks(t, f)
	if len(items) != 2 || items[1]["recurrence"].(map[string]any)["date"] != "2026-12-21" {
		t.Fatal("weekly cadence drifted")
	}
}

func TestRecurrenceRestorePreservesCompletionTime(t *testing.T) {
	f := newTagFixture(t)
	root := f.request(t, "POST", "/tasks", map[string]any{"plannedDate": time.Now().UTC().Format("2006-01-02"), "title": "Restore history", "recurrence": recurrenceRule("completion", 2)}, 201)
	id := root["id"].(string)
	when := time.Now().UTC().AddDate(0, 0, -2).Truncate(time.Second)
	f.request(t, "POST", "/tasks/"+id+"/complete", map[string]any{"completedAt": when.Format(time.RFC3339)}, 200)
	f.request(t, "DELETE", "/tasks/"+id, nil, 204)
	restored := f.request(t, "POST", "/tasks/"+id+"/restore", nil, 200)
	actual, err := time.Parse(time.RFC3339, restored["recurrence"].(map[string]any)["completedAt"].(string))
	if err != nil || !actual.Equal(when) {
		t.Fatal("restoring completed occurrence changed historical completion time")
	}
}
