package tracker_test

import (
	"strings"
	"testing"
)

func TestIntegrationTokenRotationAndIsolation(t *testing.T) {
	f := newTagFixture(t)
	session := f.accessToken
	status := f.request(t, "GET", "/me/integration-token", nil, 200)
	if status["exists"] != false {
		t.Fatal("unexpected token")
	}
	first := f.request(t, "POST", "/me/integration-token", nil, 201)["token"].(string)
	if len(first) != 43 {
		t.Fatal("invalid token format")
	}
	status = f.request(t, "GET", "/me/integration-token", nil, 200)
	if status["exists"] != true || status["token"] != nil {
		t.Fatal("status exposed token or lost metadata")
	}
	f.accessToken = first
	f.request(t, "GET", "/tasks", nil, 200)
	f.request(t, "POST", "/me/integration-token", nil, 401)
	f.request(t, "DELETE", "/me/integration-token", nil, 401)
	f.request(t, "PATCH", "/me", map[string]any{"avatarEmoji": "🙂"}, 401)
	f.accessToken = session
	second := f.request(t, "POST", "/me/integration-token", nil, 201)["token"].(string)
	if first == second {
		t.Fatal("token reused")
	}
	f.accessToken = first
	f.request(t, "GET", "/tasks", nil, 401)
	f.accessToken = second
	task := f.request(t, "POST", "/tasks", map[string]any{"title": "MCP owner task"}, 201)
	account := f.request(t, "POST", "/auth/register", map[string]any{"username": "other_mcp_owner", "password": "other-mcp-owner-password"}, 201)
	f.accessToken = account["accessToken"].(string)
	f.request(t, "GET", "/tasks/"+task["id"].(string), nil, 404)
	third := f.request(t, "POST", "/me/integration-token", nil, 201)["token"].(string)
	f.accessToken = third
	f.request(t, "GET", "/tasks/"+task["id"].(string), nil, 404)
	f.accessToken = second
	f.request(t, "GET", "/tasks/"+task["id"].(string), nil, 200)
	f.accessToken = session
	f.request(t, "DELETE", "/me/integration-token", nil, 204)
	f.accessToken = second
	f.request(t, "GET", "/tasks", nil, 401)
	f.accessToken = session
	f.request(t, "GET", "/me", nil, 200)
	f.accessToken = strings.Repeat("a", 43)
	f.request(t, "GET", "/tasks", nil, 401)
}
