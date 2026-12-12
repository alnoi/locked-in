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
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
)

func TestProjectDeadlines(t *testing.T) {
	tests := []struct {
		name            string
		projectField    string
		projectDeadline string
		earlyField      string
		earlyDeadline   string
		shorter         string
		later           string
	}{
		{name: "date", projectField: "deadlineDate", projectDeadline: "2026-12-20", earlyField: "deadlineDate", earlyDeadline: "2026-12-10", shorter: "2026-12-09", later: "2026-12-25"},
		{name: "instant", projectField: "deadlineAt", projectDeadline: "2026-12-20T12:00:00Z", earlyField: "deadlineAt", earlyDeadline: "2026-12-10T12:00:00Z", shorter: "2026-12-09T12:00:00Z", later: "2026-12-25T12:00:00Z"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			project := f.request(t, "POST", "/tasks", map[string]any{"title": "Project", "isProject": true, tt.projectField: tt.projectDeadline}, 201)["id"].(string)
			inherited := f.request(t, "POST", "/tasks", map[string]any{"title": "Inherited", "parentID": project}, 201)
			id := inherited["id"].(string)
			if !matchesDeadline(inherited[tt.projectField], tt.projectDeadline, tt.projectField) {
				t.Fatalf("missing inheritance=%v", inherited)
			}
			own := f.request(t, "POST", "/tasks", map[string]any{"title": "Early", "parentID": project, tt.earlyField: tt.earlyDeadline}, 201)
			ownID := own["id"].(string)
			unchanged := own["updatedAt"]
			f.request(t, "PATCH", "/tasks/"+project, map[string]any{tt.projectField: tt.later}, 200)
			inherited = f.request(t, "GET", "/tasks/"+id, nil, 200)
			if !matchesDeadline(inherited[tt.projectField], tt.projectDeadline, tt.projectField) {
				t.Fatalf("later project moved child=%v", inherited)
			}
			own = f.request(t, "GET", "/tasks/"+ownID, nil, 200)
			if !matchesDeadline(own[tt.earlyField], tt.earlyDeadline, tt.earlyField) || own["updatedAt"] != unchanged {
				t.Fatalf("valid child changed=%v", own)
			}
			done := f.request(t, "POST", "/tasks/"+id+"/complete", nil, 200)
			f.request(t, "PATCH", "/tasks/"+project, map[string]any{tt.projectField: tt.shorter}, 200)
			completed := f.request(t, "GET", "/tasks/"+id, nil, 200)
			if !matchesDeadline(completed[tt.projectField], tt.projectDeadline, tt.projectField) || completed["updatedAt"] != done["updatedAt"] {
				t.Fatalf("completed child changed=%v", completed)
			}
			for _, childID := range []string{ownID} {
				child := f.request(t, "GET", "/tasks/"+childID, nil, 200)
				if !matchesDeadline(child[tt.projectField], tt.shorter, tt.projectField) {
					t.Fatalf("not bounded=%v", child)
				}
			}
			rejected := f.request(t, "PATCH", "/tasks/"+ownID, map[string]any{tt.earlyField: tt.later}, 200)
			if !matchesDeadline(rejected[tt.projectField], tt.shorter, tt.projectField) {
				t.Fatalf("late override=%v", rejected)
			}
			equal := f.request(t, "PATCH", "/tasks/"+ownID, map[string]any{tt.earlyField: tt.shorter}, 200)
			if !matchesDeadline(equal[tt.projectField], tt.shorter, tt.projectField) {
				t.Fatalf("equal=%v", equal)
			}
			f.request(t, "PATCH", "/tasks/"+project, map[string]any{"clearDeadlineDate": true, "clearDeadlineAt": true}, 200)
			own = f.request(t, "GET", "/tasks/"+ownID, nil, 200)
			if !matchesDeadline(own[tt.projectField], tt.shorter, tt.projectField) {
				t.Fatalf("removing parent deadline cleared child=%v", own)
			}
		})
	}
}

func TestProjectDeadlineMoveAndReminder(t *testing.T) {
	tests := []struct{ name string }{{name: "moving_and_clearing_keeps_bound"}}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			first := f.request(t, "POST", "/tasks", map[string]any{"title": "First", "isProject": true, "deadlineAt": "2026-12-20T12:00:00Z"}, 201)["id"].(string)
			second := f.request(t, "POST", "/tasks", map[string]any{"title": "Second", "isProject": true, "deadlineDate": "2026-12-10"}, 201)["id"].(string)
			child := f.request(t, "POST", "/tasks", map[string]any{"title": "Alarm", "parentID": first, "reminderMode": "alarm"}, 201)
			id := child["id"].(string)
			if !matchesDeadline(child["deadlineAt"], "2026-12-20T12:00:00Z", "deadlineAt") || child["reminderMode"] != "alarm" {
				t.Fatalf("alarm inheritance=%v", child)
			}
			moved := f.request(t, "PATCH", "/tasks/"+id, map[string]any{"parentID": second}, 200)
			if moved["deadlineDate"] != "2026-12-10" || moved["deadlineAt"] != nil || moved["reminderMode"] != "notification" {
				t.Fatalf("move=%v", moved)
			}
			cleared := f.request(t, "PATCH", "/tasks/"+id, map[string]any{"clearDeadlineDate": true}, 200)
			if cleared["deadlineDate"] != "2026-12-10" {
				t.Fatalf("clear must inherit=%v", cleared)
			}
			detached := f.request(t, "PATCH", "/tasks/"+id, map[string]any{"clearParentID": true}, 200)
			if detached["deadlineDate"] != "2026-12-10" {
				t.Fatalf("detach changed deadline=%v", detached)
			}
			f.request(t, "DELETE", "/tasks/"+id, nil, 204)
			f.request(t, "PATCH", "/tasks/"+second, map[string]any{"deadlineDate": "2026-12-01"}, 200)
			f.request(t, "POST", "/tasks/"+id+"/restore", nil, 200)
			f.request(t, "PATCH", "/tasks/"+id, map[string]any{"parentID": second}, 200)
			child = f.request(t, "GET", "/tasks/"+id, nil, 200)
			if child["deadlineDate"] != "2026-12-01" {
				t.Fatalf("restore/move=%v", child)
			}
			token := f.accessToken
			registered := f.request(t, "POST", "/auth/register", map[string]any{"username": "other_deadline", "password": "deadline-test-password"}, 201)
			f.accessToken = registered["accessToken"].(string)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Foreign child", "parentID": second}, 404)
			f.request(t, "PATCH", "/tasks/"+second, map[string]any{"deadlineDate": "2026-12-30"}, 404)
			f.accessToken = token
			child = f.request(t, "GET", "/tasks/"+id, nil, 200)
			if child["deadlineDate"] != "2026-12-01" {
				t.Fatalf("other owner changed deadline=%v", child)
			}
		})
	}
}

func TestProjectDeadlineMigration(t *testing.T) {
	tests := []struct{ name string }{{name: "upgrade_only_missing_or_later"}}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			project := f.request(t, "POST", "/tasks", map[string]any{"title": "Project", "isProject": true, "deadlineDate": "2026-12-10"}, 201)["id"].(string)
			missing := f.request(t, "POST", "/tasks", map[string]any{"title": "Missing", "parentID": project}, 201)["id"].(string)
			late := f.request(t, "POST", "/tasks", map[string]any{"title": "Late", "parentID": project}, 201)["id"].(string)
			early := f.request(t, "POST", "/tasks", map[string]any{"title": "Early", "parentID": project, "deadlineDate": "2026-12-01"}, 201)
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
			if _, err = provider.DownTo(context.Background(), 33); err != nil {
				t.Fatal(err)
			}
			if _, err = pool.Exec(context.Background(), "UPDATE tasks SET deadline_date=NULL WHERE id=@id", pgx.NamedArgs{"id": missing}); err != nil {
				t.Fatal(err)
			}
			if _, err = pool.Exec(context.Background(), "UPDATE tasks SET deadline_date='2026-12-20' WHERE id=@id", pgx.NamedArgs{"id": late}); err != nil {
				t.Fatal(err)
			}
			if _, err = provider.Up(context.Background()); err != nil {
				t.Fatal(err)
			}
			for _, id := range []string{missing, late} {
				child := f.request(t, "GET", "/tasks/"+id, nil, 200)
				if child["deadlineDate"] != "2026-12-10" {
					t.Fatalf("migration=%v", child)
				}
			}
			preserved := f.request(t, "GET", "/tasks/"+early["id"].(string), nil, 200)
			if preserved["deadlineDate"] != early["deadlineDate"] || preserved["updatedAt"] != early["updatedAt"] {
				t.Fatalf("valid date rewritten=%v", preserved)
			}
			sql, err := os.ReadFile(filepath.Join(f.settings.MigrationsPath, "00034_constrain_project_task_deadlines.sql"))
			if err != nil {
				t.Fatal(err)
			}
			up := strings.Split(strings.TrimPrefix(string(sql), "-- +goose Up"), "-- +goose Down")[0]
			if _, err = pool.Exec(context.Background(), up); err != nil {
				t.Fatal(err)
			}
			if _, err = provider.DownTo(context.Background(), 33); err != nil {
				t.Fatal(err)
			}
			preserved = f.request(t, "GET", "/tasks/"+missing, nil, 200)
			if preserved["deadlineDate"] != "2026-12-10" {
				t.Fatalf("rollback erased date=%v", preserved)
			}
			if _, err = provider.Up(context.Background()); err != nil {
				t.Fatal(err)
			}
		})
	}
}

func matchesDeadline(actual any, expected, field string) bool {
	if field == "deadlineDate" {
		return actual == expected
	}
	text, ok := actual.(string)
	if !ok {
		return false
	}
	first, err := time.Parse(time.RFC3339Nano, text)
	if err != nil {
		return false
	}
	second, err := time.Parse(time.RFC3339Nano, expected)
	if err != nil {
		return false
	}
	return first.Equal(second)
}
