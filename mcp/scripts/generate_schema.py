from pathlib import Path
import json
root = Path(__file__).resolve().parents[2]
api = json.loads((root / 'backend/api/service/local_tracker/openapi.yaml').read_text())
schemas = api['components']['schemas']
def convert(value):
    if isinstance(value, dict):
        result = {key: convert(item) for key, item in value.items() if key != 'nullable'}
        if '$ref' in result:
            result['$ref'] = result['$ref'].replace('#/components/schemas/', '#/$defs/')
        if result.get('type') == 'object':
            result['additionalProperties'] = False
        return result
    if isinstance(value, list):
        return [convert(item) for item in value]
    return value
(root / 'mcp/internal/server/api-schema.json').write_text(json.dumps(convert(schemas), ensure_ascii=False, indent=2) + '\n')
