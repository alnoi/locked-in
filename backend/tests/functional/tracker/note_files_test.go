package tracker_test

import (
	"bytes"
	"encoding/base64"
	"io"
	"mime"
	"net/http"
	"testing"

	"github.com/google/uuid"
)

func TestNoteFileAttachments(t *testing.T) {
	base := newTagFixture(t)
	settings := base.settings
	settings.Server.MaxBodyBytes = 32 << 20
	f := startFixture(t, settings)
	f.accessToken = base.accessToken
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "Files"}, 201)
	content := append([]byte("%PDF-1.7\n"), make([]byte, 1<<20)...)
	id := uuid.NewString()
	upload := map[string]any{"id": id, "fileName": "Документ.pdf", "contentType": "application/pdf", "data": base64.StdEncoding.EncodeToString(content)}
	note := f.request(t, "POST", "/comments", map[string]any{"taskID": task["id"], "text": "", "images": []any{upload}}, 201)
	path := "/comments/" + note["id"].(string)
	verifyNoteFile(t, f, path+"/images/"+id, "Документ.pdf", content)
	f.request(t, "PATCH", path, map[string]any{"text": "Keep files", "images": []any{map[string]any{"id": id}}}, 200)
	verifyNoteFile(t, f, path+"/images/"+id, "Документ.pdf", content)
	emptyID := uuid.NewString()
	f.request(t, "PATCH", path, map[string]any{"images": []any{map[string]any{"id": id}, map[string]any{"id": emptyID, "fileName": "empty.txt", "contentType": "text/plain", "data": ""}}}, 200)
	verifyNoteFile(t, f, path+"/images/"+emptyID, "empty.txt", []byte{})
	large := base64.StdEncoding.EncodeToString(make([]byte, 10<<20))
	f.request(t, "PATCH", path, map[string]any{"text": "Must roll back", "images": []any{
		map[string]any{"id": id},
		map[string]any{"id": uuid.NewString(), "fileName": "first.bin", "contentType": "application/octet-stream", "data": large},
		map[string]any{"id": uuid.NewString(), "fileName": "second.bin", "contentType": "application/octet-stream", "data": large},
	}}, 400)
	unchanged := f.request(t, "GET", path, nil, 200)
	if unchanged["text"] != "Keep files" || len(unchanged["images"].([]any)) != 2 {
		t.Fatal("total size rejection did not roll back note and attachments")
	}

	f.request(t, "DELETE", path, nil, 204)
	f.request(t, "POST", path+"/restore", nil, 200)
	verifyNoteFile(t, f, path+"/images/"+id, "Документ.pdf", content)
	f.request(t, "PATCH", path, map[string]any{"images": []any{}}, 200)
	f.request(t, "GET", path+"/images/"+id, nil, 404)
}

func verifyNoteFile(t *testing.T, f *fixture, path, name string, expected []byte) {
	t.Helper()
	request, err := http.NewRequestWithContext(t.Context(), "GET", f.server.URL+"/api/v1"+path, nil)
	if err != nil {
		t.Fatal(err)
	}
	request.Header.Set("Authorization", "Bearer "+f.accessToken)
	response, err := f.server.Client().Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer response.Body.Close()
	data, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatal(err)
	}
	if response.StatusCode != 200 || !bytes.Equal(data, expected) {
		t.Fatalf("file status=%d size=%d", response.StatusCode, len(data))
	}
	kind, params, err := mime.ParseMediaType(response.Header.Get("Content-Disposition"))
	if err != nil || kind != "attachment" || params["filename"] != name || response.Header.Get("Content-Type") != "application/octet-stream" || response.Header.Get("X-Content-Type-Options") != "nosniff" {
		t.Fatal("unsafe or incorrect attachment headers")
	}
}
