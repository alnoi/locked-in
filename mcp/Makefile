.PHONY: generate build test fmt

generate:
	$(MAKE) -C ../backend gen-oapi
	python3 scripts/generate_schema.py
build: generate
	go build -trimpath -o bin/trackit-mcp ./cmd/trackit-mcp
test: generate
	go test ./... -count=1
fmt:
	gofmt -w cmd internal
