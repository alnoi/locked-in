package tracker_test

import "testing"

func TestBoardInheritedTagExclusions(t *testing.T) {
	tests := []struct {
		name    string
		exclude bool
	}{{name: "inherit_by_default"}, {name: "disable_parent_tag", exclude: true}}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := newTagFixture(t)
			first := f.request(t, "POST", "/tags", map[string]any{"name": "Parent"}, 201)["id"].(string)
			second := f.request(t, "POST", "/tags", map[string]any{"name": "Own"}, 201)["id"].(string)
			root := f.request(t, "POST", "/boards", map[string]any{"name": "Root"}, 201)["id"].(string)
			list := f.request(t, "POST", "/lists", map[string]any{"name": "Todo", "boardID": root}, 201)["id"].(string)
			parent := f.request(t, "POST", "/boards", map[string]any{"name": "Parent", "parentID": root, "tagIDs": []string{first}}, 201)["id"].(string)
			excluded := []string{}
			if tt.exclude {
				excluded = append(excluded, first)
			}
			child := f.request(t, "POST", "/boards", map[string]any{"name": "Child", "parentID": parent, "tagIDs": []string{second}, "excludedInheritedTagIDs": excluded}, 201)["id"].(string)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Both", "listID": list, "tagIDs": []string{first, second}}, 201)
			f.request(t, "POST", "/tasks", map[string]any{"title": "Own only", "listID": list, "tagIDs": []string{second}}, 201)
			loaded := f.request(t, "GET", "/boards/"+child, nil, 200)
			if len(loaded["excludedInheritedTagIDs"].([]any)) != len(excluded) {
				t.Fatalf("board=%v", loaded)
			}
			f.request(t, "PATCH", "/boards/"+child, map[string]any{"name": "Renamed"}, 200)
			result := f.request(t, "GET", "/tasks?boardID="+child, nil, 200)
			expected := 1
			if tt.exclude {
				expected = 2
			}
			if len(result["items"].([]any)) != expected {
				t.Fatalf("tasks=%v", result)
			}
			leaf := f.request(t, "POST", "/boards", map[string]any{"name": "Leaf", "parentID": child}, 201)["id"].(string)
			result = f.request(t, "GET", "/tasks?boardID="+leaf, nil, 200)
			if len(result["items"].([]any)) != expected {
				t.Fatal("descendant lost filter")
			}
			f.request(t, "PATCH", "/boards/"+child, map[string]any{"excludedInheritedTagIDs": []string{}}, 200)
			result = f.request(t, "GET", "/tasks?boardID="+child, nil, 200)
			if len(result["items"].([]any)) != 1 {
				t.Fatal("clearing exclusions did not restore inheritance")
			}
			nextTag := f.request(t, "POST", "/tags", map[string]any{"name": "New parent tag"}, 201)["id"].(string)
			newest := f.request(t, "POST", "/tasks", map[string]any{"title": "New parent filter", "listID": list, "tagIDs": []string{first, second, nextTag}}, 201)["id"]
			f.request(t, "PATCH", "/boards/"+parent, map[string]any{"tagIDs": []string{first, nextTag}}, 200)
			result = f.request(t, "GET", "/tasks?boardID="+leaf, nil, 200)
			items := result["items"].([]any)
			if len(items) != 1 || items[0].(map[string]any)["id"] != newest {
				t.Fatal("new parent tag was not inherited")
			}
			ownerToken := f.accessToken
			account := f.request(t, "POST", "/auth/register", map[string]any{"username": "other_board_owner", "password": "other-board-password"}, 201)
			f.accessToken = account["accessToken"].(string)
			foreign := f.request(t, "POST", "/tags", map[string]any{"name": "Foreign"}, 201)["id"]
			f.accessToken = ownerToken
			f.request(t, "PATCH", "/boards/"+child, map[string]any{"excludedInheritedTagIDs": []any{foreign}}, 404)
			f.request(t, "POST", "/boards", map[string]any{"name": "Invalid root", "excludedInheritedTagIDs": []string{first}}, 400)
		})
	}
}
