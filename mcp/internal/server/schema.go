package server

import (
	_ "embed"
	"encoding/json"
	"strings"
)

//go:embed api-schema.json
var schemaJSON []byte

func apiSchema(name string) map[string]any {
	var definitions map[string]any
	if err := json.Unmarshal(schemaJSON, &definitions); err != nil {
		panic(err)
	}
	value := definitions[name].(map[string]any)
	result := map[string]any{}
	for key, item := range value {
		result[key] = item
	}
	selected := map[string]any{}
	var visit func(any)
	visit = func(node any) {
		switch item := node.(type) {
		case map[string]any:
			if reference, ok := item["$ref"].(string); ok {
				key := strings.TrimPrefix(reference, "#/$defs/")
				if _, exists := selected[key]; !exists {
					selected[key] = definitions[key]
					visit(definitions[key])
				}
			}
			for _, child := range item {
				visit(child)
			}
		case []any:
			for _, child := range item {
				visit(child)
			}
		}
	}
	visit(result)
	if len(selected) > 0 {
		result["$defs"] = selected
	}
	return result
}
func object(properties map[string]any, required ...string) map[string]any {
	result := map[string]any{"type": "object", "properties": properties, "additionalProperties": false}
	if len(required) > 0 {
		result["required"] = required
	}
	return result
}
func text() map[string]any           { return map[string]any{"type": "string"} }
func identifier() map[string]any     { return map[string]any{"type": "string", "format": "uuid"} }
func array(items any) map[string]any { return map[string]any{"type": "array", "items": items} }
func boolean() map[string]any        { return map[string]any{"type": "boolean"} }
func dateRangeSchema() map[string]any {
	return object(map[string]any{"from": map[string]any{"type": "string", "description": "Inclusive local date YYYY-MM-DD in the account time zone."}, "to": map[string]any{"type": "string", "description": "Exclusive local date YYYY-MM-DD; up to 31 days after from."}}, "from", "to")
}

func normalizeSchema(value any) any {
	root, ok := value.(map[string]any)
	if !ok {
		return value
	}
	var definitions any
	var visit func(any)
	visit = func(node any) {
		switch item := node.(type) {
		case map[string]any:
			if defs, exists := item["$defs"]; exists {
				definitions = defs
				delete(item, "$defs")
			}
			for _, child := range item {
				visit(child)
			}
		case []any:
			for _, child := range item {
				visit(child)
			}
		}
	}
	visit(root)
	if definitions != nil {
		root["$defs"] = definitions
	}
	return root
}
