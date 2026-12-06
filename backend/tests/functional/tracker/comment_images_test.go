package tracker_test

import (
	"bytes"
	"context"
	"encoding/base64"
	"image"
	"image/png"
	"io"
	"net/http"
	"os"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"

	"github.com/google/uuid"
)

func TestNoteImages(t *testing.T) {
	f := newTagFixture(t)
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "Image notes"}, http.StatusCreated)
	var picture bytes.Buffer
	if err := png.Encode(&picture, image.NewNRGBA(image.Rect(0, 0, 2, 2))); err != nil {
		t.Fatal(err)
	}
	imageID := uuid.NewString()
	attachment := map[string]any{"id": imageID, "contentType": "image/png", "fileName": "picture.png", "data": base64.StdEncoding.EncodeToString(picture.Bytes())}
	created := f.request(t, "POST", "/comments", map[string]any{"taskID": task["id"], "text": "First line\nSecond line", "images": []any{attachment}}, http.StatusCreated)
	path := "/comments/" + created["id"].(string)
	images := created["images"].([]any)
	metadata := images[0].(map[string]any)
	if len(images) != 1 || metadata["id"] != imageID || metadata["byteSize"] != float64(picture.Len()) || metadata["data"] != nil {
		t.Fatal("incorrect attachment metadata")
	}
	noteImageRequest(t, f, path+"/images/"+imageID, http.StatusOK, picture.Bytes())
	updated := f.request(t, "PATCH", path, map[string]any{"text": "Changed\ntext"}, http.StatusOK)
	if updated["text"] != "Changed\ntext" || len(updated["images"].([]any)) != 1 {
		t.Fatal("text edit lost newlines or images")
	}
	f.request(t, "PATCH", path, map[string]any{"text": "", "images": []any{map[string]any{"id": imageID}}}, http.StatusOK)
	f.request(t, "PATCH", path, map[string]any{"images": []any{}}, http.StatusBadRequest)
	noteImageRequest(t, f, path+"/images/"+imageID, http.StatusOK, picture.Bytes())
	f.request(t, "PATCH", path, map[string]any{"text": "Must roll back", "images": []any{map[string]any{"id": uuid.NewString()}}}, http.StatusBadRequest)
	unchanged := f.request(t, "GET", path, nil, http.StatusOK)
	if unchanged["text"] != "" || len(unchanged["images"].([]any)) != 1 {
		t.Fatal("invalid attachment did not roll back note changes")
	}
	another := f.request(t, "POST", "/comments", map[string]any{"taskID": task["id"], "text": "Another note"}, http.StatusCreated)
	f.request(t, "PATCH", "/comments/"+another["id"].(string), map[string]any{"images": []any{map[string]any{"id": imageID}}}, http.StatusBadRequest)
	registered := f.request(t, "POST", "/auth/register", map[string]any{"username": "other_image_owner", "password": "image-test-password", "timeZone": "UTC"}, http.StatusCreated)
	other := *f
	other.accessToken = registered["accessToken"].(string)
	noteImageRequest(t, &other, path+"/images/"+imageID, http.StatusNotFound, nil)
	foreignTask := other.request(t, "POST", "/tasks", map[string]any{"title": "Foreign"}, http.StatusCreated)
	other.request(t, "POST", "/comments", map[string]any{"taskID": foreignTask["id"], "text": "Foreign", "images": []any{attachment}}, http.StatusBadRequest)
	f.request(t, "DELETE", path, nil, http.StatusNoContent)
	noteImageRequest(t, f, path+"/images/"+imageID, http.StatusNotFound, nil)
	f.request(t, "POST", path+"/restore", nil, http.StatusOK)
	noteImageRequest(t, f, path+"/images/"+imageID, http.StatusOK, picture.Bytes())
	f.request(t, "PATCH", path, map[string]any{"text": "Text only", "images": []any{}}, http.StatusOK)
	noteImageRequest(t, f, path+"/images/"+imageID, http.StatusNotFound, nil)
	f.request(t, "PATCH", path, map[string]any{"images": []any{map[string]any{"id": imageID}}}, http.StatusOK)
	noteImageRequest(t, f, path+"/images/"+imageID, http.StatusOK, picture.Bytes())
	f.request(t, "DELETE", "/tasks/"+task["id"].(string), nil, http.StatusNoContent)
	noteImageRequest(t, f, path+"/images/"+imageID, http.StatusNotFound, nil)
}

func TestNoteImageValidation(t *testing.T) {
	f := newTagFixture(t)
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "Image validation"}, http.StatusCreated)
	cases := []struct {
		name   string
		images []any
	}{
		{"unknown_reference", []any{map[string]any{"id": uuid.NewString()}}},
		{"not_an_image", []any{map[string]any{"id": uuid.NewString(), "contentType": "image/png", "fileName": "x.png", "data": base64.StdEncoding.EncodeToString([]byte("not an image"))}}},
		{"oversize", []any{map[string]any{"id": uuid.NewString(), "contentType": "image/png", "fileName": "x.png", "data": base64.StdEncoding.EncodeToString(make([]byte, 524289))}}},
	}
	for _, test := range cases {
		t.Run(test.name, func(t *testing.T) {
			f.request(t, "POST", "/comments", map[string]any{"taskID": task["id"], "text": "Note", "images": test.images}, http.StatusBadRequest)
		})
	}
	empty := f.request(t, "GET", "/comments?taskID="+task["id"].(string), nil, http.StatusOK)
	if empty["total"] != float64(0) {
		t.Fatal("invalid images left stored notes")
	}
}

func noteImageRequest(t *testing.T, f *fixture, path string, status int, expected []byte) {
	t.Helper()
	request, err := http.NewRequestWithContext(t.Context(), "GET", f.server.URL+"/api/v1"+path, nil)
	if err != nil {
		t.Fatal(err)
	}
	if f.accessToken != "" {
		request.Header.Set("Authorization", "Bearer "+f.accessToken)
	}
	response, err := f.server.Client().Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	data, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatal(err)
	}
	if response.StatusCode != status {
		t.Fatalf("image status=%d want %d: %s", response.StatusCode, status, data)
	}
	if status == http.StatusOK && (!bytes.Equal(data, expected) || response.Header.Get("Content-Type") != "image/png") {
		t.Fatal("image contents or type changed")
	}
}

func TestNoteImageMigrations(t *testing.T) {
	f := newTagFixture(t)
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
	for range 2 {
		if _, err := provider.DownTo(context.Background(), 21); err != nil {
			t.Fatal(err)
		}
		if _, err := provider.Up(context.Background()); err != nil {
			t.Fatal(err)
		}
	}
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "After migrations"}, http.StatusCreated)
	f.request(t, "POST", "/comments", map[string]any{"taskID": task["id"], "text": "Still works"}, http.StatusCreated)
}
