package tracker_test

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
)

func TestCalendarBlockIndividualOccurrence(t *testing.T) {
	f := newTagFixture(t)
	block := f.request(t, "POST", "/calendar-blocks", blockInput(), 201)
	id := block["id"].(string)
	path := "/calendar-blocks/" + id + "/occurrences/2026-12-11"
	if len(block["exceptions"].([]any)) != 0 {
		t.Fatal("new block has exceptions")
	}
	change := map[string]any{"startsAt": "2026-12-11T12:00:00Z", "durationMinutes": 90}
	for range 2 {
		block = f.request(t, "PUT", path, change, 200)
	}
	actualStart, err := time.Parse(time.RFC3339, block["startsAt"].(string))
	if err != nil {
		t.Fatal(err)
	}
	if !actualStart.Equal(time.Date(2026, 12, 10, 10, 0, 0, 0, time.UTC)) {
		t.Fatal("single move changed template start")
	}
	if block["durationMinutes"] != float64(60) || len(block["weekdays"].([]any)) != 5 {
		t.Fatal("single move changed template schedule")
	}
	exceptions := block["exceptions"].([]any)
	if len(exceptions) != 1 {
		t.Fatal("retry duplicated exception")
	}
	exception := exceptions[0].(map[string]any)
	if exception["occurrenceDate"] != "2026-12-11" || exception["durationMinutes"] != float64(90) {
		t.Fatal("exception did not preserve original date and duration")
	}
	loaded := f.request(t, "GET", "/calendar-blocks", nil, 200)["items"].([]any)[0].(map[string]any)
	if len(loaded["exceptions"].([]any)) != 1 {
		t.Fatal("exception unavailable to another device read")
	}
	updated := blockInput()
	updated["title"] = "Lunch renamed"
	block = f.request(t, "PATCH", "/calendar-blocks/"+id, updated, 200)
	if len(block["exceptions"].([]any)) != 1 {
		t.Fatal("template edit erased individual exception")
	}
	change["durationMinutes"] = 30
	block = f.request(t, "PUT", path, change, 200)
	if len(block["exceptions"].([]any)) != 1 || block["exceptions"].([]any)[0].(map[string]any)["durationMinutes"] != float64(30) {
		t.Fatal("moving same occurrence failed to replace exception")
	}
	f.request(t, "DELETE", "/calendar-blocks/"+id, nil, 204)
	block = f.request(t, "POST", "/calendar-blocks/"+id+"/restore", nil, 200)
	if len(block["exceptions"].([]any)) != 1 {
		t.Fatal("restore lost individual exception")
	}
	for range 2 {
		block = f.request(t, "DELETE", path, nil, 200)
	}
	if len(block["exceptions"].([]any)) != 0 {
		t.Fatal("reset did not restore original schedule")
	}
}
func TestCalendarBlockOccurrenceValidationAndIsolation(t *testing.T) {
	f := newTagFixture(t)
	block := f.request(t, "POST", "/calendar-blocks", blockInput(), 201)
	id := block["id"].(string)
	input := map[string]any{"startsAt": "2026-12-11T12:00:00Z", "durationMinutes": 60}
	for _, date := range []string{"2026-12-12", "2026-12-09", "2026-02-30", "not-a-date"} {
		f.request(t, "PUT", "/calendar-blocks/"+id+"/occurrences/"+date, input, 400)
	}
	input["durationMinutes"] = 0
	path := "/calendar-blocks/" + id + "/occurrences/2026-12-11"
	f.request(t, "PUT", path, input, 400)
	input["durationMinutes"] = 60
	f.request(t, "PUT", path, map[string]any{"durationMinutes": 60}, 400)
	registered := f.request(t, "POST", "/auth/register", map[string]any{"username": "other_occurrence", "password": "occurrence-test-password"}, 201)
	other := *f
	other.accessToken = registered["accessToken"].(string)
	other.request(t, "PUT", path, input, 404)
	other.request(t, "DELETE", path, nil, 404)
	block = f.request(t, "GET", "/calendar-blocks", nil, 200)["items"].([]any)[0].(map[string]any)
	if len(block["exceptions"].([]any)) != 0 {
		t.Fatal("invalid or foreign operation changed exceptions")
	}
	once := blockInput()
	once["weekdays"] = []int{}
	oneID := f.request(t, "POST", "/calendar-blocks", once, 201)["id"].(string)
	f.request(t, "PUT", "/calendar-blocks/"+oneID+"/occurrences/2026-12-10", input, 400)
	unauthenticated := *f
	unauthenticated.accessToken = ""
	unauthenticated.request(t, "PUT", path, input, 401)
	unauthenticated.request(t, "DELETE", path, nil, 401)
}
func TestCalendarBlockExceptionsMigrationLifecycle(t *testing.T) {
	f := newTagFixture(t)
	block := f.request(t, "POST", "/calendar-blocks", blockInput(), 201)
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
	if _, err := provider.DownTo(context.Background(), 29); err != nil {
		t.Fatal(err)
	}
	if _, err := provider.Up(context.Background()); err != nil {
		t.Fatal(err)
	}
	f.request(t, "PUT", "/calendar-blocks/"+block["id"].(string)+"/occurrences/2026-12-11", map[string]any{"startsAt": "2026-12-11T12:00:00Z", "durationMinutes": 60}, 200)
}
