package tracker_test

import (
	"context"
	"os"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"

	"github.com/google/uuid"
)

func blockInput() map[string]any {
	return map[string]any{"title": "Lunch", "kind": "lunch", "startsAt": "2026-12-10T10:00:00Z", "durationMinutes": 60, "weekdays": []int{1, 2, 3, 4, 5}, "timeZone": "Europe/Moscow"}
}
func TestCalendarBlocksLifecycleAndIsolation(t *testing.T) {
	f := newTagFixture(t)
	input := blockInput()
	id := uuid.NewString()
	input["id"] = id
	block := f.request(t, "POST", "/calendar-blocks", input, 201)
	if block["id"] != id || block["durationMinutes"] != float64(60) {
		t.Fatalf("unexpected block=%v", block)
	}
	input["title"] = "Retry must not replace title"
	replay := f.request(t, "POST", "/calendar-blocks", input, 201)
	if replay["title"] != "Lunch" {
		t.Fatal("create replay overwrote existing block")
	}
	collection := f.request(t, "GET", "/calendar-blocks", nil, 200)
	if collection["total"] != float64(1) {
		t.Fatal("replay duplicated block")
	}
	tasks := f.request(t, "GET", "/tasks", nil, 200)
	if tasks["total"] != float64(0) {
		t.Fatal("calendar block leaked into tasks")
	}
	changed := blockInput()
	changed["title"] = "Sleep"
	changed["kind"] = "sleep"
	changed["startsAt"] = "2026-12-10T20:00:00Z"
	changed["durationMinutes"] = 540
	changed["weekdays"] = []int{}
	updated := f.request(t, "PATCH", "/calendar-blocks/"+id, changed, 200)
	if updated["title"] != "Sleep" || len(updated["weekdays"].([]any)) != 0 || updated["durationMinutes"] != float64(540) {
		t.Fatal("update did not replace schedule")
	}
	registered := f.request(t, "POST", "/auth/register", map[string]any{"username": "other_blocks", "password": "block-test-password"}, 201)
	other := *f
	other.accessToken = registered["accessToken"].(string)
	foreign := other.request(t, "GET", "/calendar-blocks", nil, 200)
	if foreign["total"] != float64(0) {
		t.Fatal("another account can read calendar blocks")
	}
	other.request(t, "PATCH", "/calendar-blocks/"+id, changed, 404)
	other.request(t, "DELETE", "/calendar-blocks/"+id, nil, 404)
	other.request(t, "POST", "/calendar-blocks/"+id+"/restore", nil, 404)
	other.request(t, "POST", "/calendar-blocks", input, 409)
	f.request(t, "DELETE", "/calendar-blocks/"+id, nil, 204)
	if f.request(t, "GET", "/calendar-blocks", nil, 200)["total"] != float64(0) {
		t.Fatal("deleted block still visible")
	}
	f.request(t, "POST", "/calendar-blocks", input, 409)
	restored := f.request(t, "POST", "/calendar-blocks/"+id+"/restore", nil, 200)
	if restored["id"] != id || restored["title"] != "Sleep" {
		t.Fatal("restore lost block data")
	}
	f.request(t, "POST", "/calendar-blocks/"+id+"/restore", nil, 200)
}
func TestCalendarBlocksValidation(t *testing.T) {
	f := newTagFixture(t)
	for _, patch := range []map[string]any{
		{"title": " "}, {"kind": "task"}, {"durationMinutes": 0}, {"durationMinutes": 1441},
		{"weekdays": []int{0}}, {"weekdays": []int{1, 1}}, {"weekdays": []int{8}}, {"timeZone": "Wrong/Zone"}, {"timeZone": ""},
	} {
		input := blockInput()
		for key, value := range patch {
			input[key] = value
		}
		f.request(t, "POST", "/calendar-blocks", input, 400)
	}
	if f.request(t, "GET", "/calendar-blocks", nil, 200)["total"] != float64(0) {
		t.Fatal("invalid requests left records")
	}
	unauthenticated := *f
	unauthenticated.accessToken = ""
	unauthenticated.request(t, "GET", "/calendar-blocks", nil, 401)
	unauthenticated.request(t, "POST", "/calendar-blocks", blockInput(), 401)
}

func TestCalendarBlocksMigrationLifecycle(t *testing.T) {
	f := newTagFixture(t)
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "Keep task through block rollback"}, 201)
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
	if _, err := provider.DownTo(context.Background(), 28); err != nil {
		t.Fatal(err)
	}
	if _, err := provider.Up(context.Background()); err != nil {
		t.Fatal(err)
	}
	loaded := f.request(t, "GET", "/tasks/"+task["id"].(string), nil, 200)
	if loaded["title"] != "Keep task through block rollback" {
		t.Fatal("calendar block migration altered task")
	}
	f.request(t, "POST", "/calendar-blocks", blockInput(), 201)
}
