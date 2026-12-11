package tracker_test

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestTaskCompletionTimestampBackfill(t *testing.T) {
	tests := []struct{ name string }{{name: "legacy_dates_and_replay"}}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			ordinary := f.request(t, "POST", "/tasks", map[string]any{"title": "Legacy completed"}, 201)["id"].(string)
			open := f.request(t, "POST", "/tasks", map[string]any{"title": "Still open"}, 201)["id"].(string)
			recurring := f.request(t, "POST", "/tasks", map[string]any{"title": "Legacy occurrence", "recurrence": recurrenceRule("schedule", 2), "plannedDate": time.Now().UTC().Format(time.DateOnly)}, 201)["id"].(string)
			exact := time.Date(2026, 11, 10, 12, 30, 0, 0, time.UTC)
			fallback := exact.Add(-24 * time.Hour)
			for _, id := range []string{ordinary, recurring} {
				f.request(t, "POST", "/tasks/"+id+"/complete", map[string]any{"completedAt": exact.Format(time.RFC3339)}, 200)
			}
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
			for _, id := range []string{ordinary, recurring} {
				if _, err := pool.Exec(context.Background(), "UPDATE tasks SET completed_at = NULL, updated_at = @updated_at WHERE id = @id", pgx.NamedArgs{"id": id, "updated_at": fallback}); err != nil {
					t.Fatal(err)
				}
			}
			migration, err := os.ReadFile(filepath.Join(f.settings.MigrationsPath, "00031_add_task_completed_at.sql"))
			if err != nil {
				t.Fatal(err)
			}
			up := strings.Split(strings.TrimPrefix(string(migration), "-- +goose Up"), "-- +goose Down")[0]
			for range 2 {
				if _, err := pool.Exec(context.Background(), up); err != nil {
					t.Fatal(err)
				}
				assertTaskCompletedAt(t, f.request(t, "GET", "/tasks/"+ordinary, nil, 200), &fallback)
				assertTaskCompletedAt(t, f.request(t, "GET", "/tasks/"+recurring, nil, 200), &exact)
				assertTaskCompletedAt(t, f.request(t, "GET", "/tasks/"+open, nil, 200), nil)
				if _, err := pool.Exec(context.Background(), "UPDATE tasks SET updated_at = @updated_at WHERE id = @id", pgx.NamedArgs{"id": ordinary, "updated_at": fallback.Add(time.Hour)}); err != nil {
					t.Fatal(err)
				}
			}
		})
	}
}
