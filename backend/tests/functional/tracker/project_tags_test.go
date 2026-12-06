package tracker_test

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
)

func TestLiveProjectTags(t *testing.T) {
	tests := []struct {
		name         string
		ownedOverlap bool
	}{{name: "inherited_tags_follow_project"}, {name: "same_tag_can_also_be_owned", ownedOverlap: true}}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			first := f.request(t, "POST", "/tags", map[string]any{"name": "Project first"}, 201)["id"].(string)
			next := f.request(t, "POST", "/tags", map[string]any{"name": "Project next"}, 201)["id"].(string)
			own := f.request(t, "POST", "/tags", map[string]any{"name": "Personal"}, 201)["id"].(string)
			project := f.request(t, "POST", "/tasks", map[string]any{"title": "Project", "isProject": true, "ownTagIDs": []string{first}}, 201)["id"].(string)
			owned := []string{own}
			if tt.ownedOverlap {
				owned = append(owned, first)
			}
			child := f.request(t, "POST", "/tasks", map[string]any{"title": "Child", "parentID": project, "ownTagIDs": owned}, 201)
			id := child["id"].(string)
			assertTagIDs(t, child, "tagIDs", []string{own, first})
			assertTagIDs(t, child, "ownTagIDs", owned)
			f.request(t, "PATCH", "/tasks/"+project, map[string]any{"ownTagIDs": []string{next}}, 200)
			child = f.request(t, "GET", "/tasks/"+id, nil, 200)
			expected := append(append([]string{}, owned...), next)
			assertTagIDs(t, child, "tagIDs", expected)
			assertTagIDs(t, child, "ownTagIDs", owned)
			filtered := f.request(t, "GET", "/tasks?parentID="+project+"&tagIDs="+next, nil, 200)
			if filtered["total"] != float64(1) {
				t.Fatalf("inherited filter=%v", filtered)
			}
			child = f.request(t, "PATCH", "/tasks/"+id, map[string]any{"tagIDs": []string{own}, "inheritProjectTags": false}, 200)
			assertTagIDs(t, child, "tagIDs", []string{own, next})
			assertTagIDs(t, child, "ownTagIDs", []string{own})
			other := f.request(t, "POST", "/tasks", map[string]any{"title": "Second", "ownTagIDs": []string{first}}, 201)["id"].(string)
			moved := f.request(t, "PATCH", "/tasks/"+id, map[string]any{"parentID": other, "tagIDs": child["tagIDs"]}, 200)
			assertTagIDs(t, moved, "tagIDs", []string{own, first})
			detached := f.request(t, "PATCH", "/tasks/"+id, map[string]any{"clearParentID": true}, 200)
			assertTagIDs(t, detached, "tagIDs", []string{own})
		})
	}
}

func TestLegacyProjectTagsMigration(t *testing.T) {
	tests := []struct{ name string }{{name: "upgrade_and_replay_preserve_tags"}}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			tag := f.request(t, "POST", "/tags", map[string]any{"name": "Inherited"}, 201)["id"].(string)
			own := f.request(t, "POST", "/tags", map[string]any{"name": "Own"}, 201)["id"].(string)
			project := f.request(t, "POST", "/tasks", map[string]any{"title": "Project", "tagIDs": []string{tag}}, 201)["id"].(string)
			child := f.request(t, "POST", "/tasks", map[string]any{"title": "Child", "parentID": project, "ownTagIDs": []string{own}}, 201)["id"].(string)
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
			if _, err := provider.DownTo(context.Background(), 19); err != nil {
				t.Fatal(err)
			}
			if _, err := provider.Up(context.Background()); err != nil {
				t.Fatal(err)
			}
			loaded := f.request(t, "GET", "/tasks/"+child, nil, 200)
			assertTagIDs(t, loaded, "tagIDs", []string{tag, own})
			assertTagIDs(t, loaded, "ownTagIDs", []string{own})
			f.request(t, "PATCH", "/tasks/"+child, map[string]any{"ownTagIDs": []string{own, tag}}, 200)
			sql, err := os.ReadFile(filepath.Join(f.settings.MigrationsPath, "00020_normalize_project_task_tags.sql"))
			if err != nil {
				t.Fatal(err)
			}
			up := strings.Split(strings.TrimPrefix(string(sql), "-- +goose Up"), "-- +goose Down")[0]
			if _, err := pool.Exec(context.Background(), up); err != nil {
				t.Fatal(err)
			}
			loaded = f.request(t, "GET", "/tasks/"+child, nil, 200)
			assertTagIDs(t, loaded, "ownTagIDs", []string{own, tag})
			f.request(t, "PATCH", "/tasks/"+project, map[string]any{"tagIDs": []string{}}, 200)
			loaded = f.request(t, "GET", "/tasks/"+child, nil, 200)
			assertTagIDs(t, loaded, "tagIDs", []string{own, tag})
		})
	}
}

func assertTagIDs(t *testing.T, value map[string]any, field string, expected []string) {
	t.Helper()
	values, ok := value[field].([]any)
	if !ok || len(values) != len(expected) {
		t.Fatalf("%s=%v want=%v", field, value[field], expected)
	}
	found := make(map[string]bool, len(values))
	for _, tag := range values {
		found[tag.(string)] = true
	}
	for _, tag := range expected {
		if !found[tag] {
			t.Fatalf("%s=%v missing=%s", field, values, tag)
		}
	}
}

func newTagFixture(t *testing.T) *fixture {
	t.Helper()
	f := newFixture(t)
	registered := f.request(t, "POST", "/auth/register", map[string]any{"username": "tags_tester", "password": "tags-test-password"}, 201)
	f.accessToken = registered["accessToken"].(string)
	return f
}
