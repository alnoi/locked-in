package trackit

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"github.com/google/uuid"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	api "github.com/alnoi/locked-in/backend/generated/service/tracker"
)

type Client struct {
	API    *api.Client
	Source string
}
type APIError struct {
	Code    string
	Message string
}

func (e *APIError) Error() string { return e.Code + ": " + e.Message }
func New(address, token string) (*Client, error) {
	parsed, err := url.Parse(address)
	if err != nil || parsed.Host == "" || parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" || (parsed.Path != "" && parsed.Path != "/") {
		return nil, errors.New("invalid_server_address")
	}
	if parsed.Scheme != "https" && !(parsed.Scheme == "http" && (parsed.Hostname() == "localhost" || parsed.Hostname() == "127.0.0.1" || parsed.Hostname() == "::1")) {
		return nil, errors.New("https_required")
	}
	decoded, decodeError := base64.RawURLEncoding.DecodeString(token)
	if len(token) != 43 || decodeError != nil || len(decoded) != 32 || strings.ContainsAny(token, "\r\n\t ") {
		return nil, errors.New("invalid_token_file")
	}
	source := strings.TrimRight(parsed.String(), "/")
	httpClient := &http.Client{Timeout: 30 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	generated, err := api.NewClient(source, api.WithHTTPClient(httpClient), api.WithRequestEditorFn(func(ctx context.Context, request *http.Request) error {
		request.Header.Set("Authorization", "Bearer "+token)
		return nil
	}))
	if err != nil {
		return nil, errors.New("invalid_client_configuration")
	}
	return &Client{API: generated, Source: source}, nil
}
func Decode[T any](response *http.Response, requestError error) (T, error) {
	var value T
	if requestError != nil {
		return value, &APIError{Code: "no_connection", Message: "No connection with server. Write outcome may be unknown; read state before retrying."}
	}
	defer response.Body.Close()
	data, err := io.ReadAll(io.LimitReader(response.Body, 32<<20+1))
	if err != nil {
		return value, &APIError{Code: "no_connection", Message: "Server response was interrupted."}
	}
	if len(data) > 32<<20 {
		return value, &APIError{Code: "response_too_large", Message: "Narrow the requested scope."}
	}
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		if response.StatusCode == 401 {
			return value, &APIError{Code: "invalid_token", Message: "The MCP token is invalid or revoked. Generate a new token in TrackIt settings."}
		}
		var business struct {
			Code string `json:"code"`
		}
		_ = json.Unmarshal(data, &business)
		messages := map[string]string{"validation_error": "Check the operation fields.", "validation": "Check the operation fields.", "not_found": "The requested item is unavailable for this account.", "conflict": "Data changed or the operation conflicts with current state. Reload context; no batch changes were saved.", "task_completed_readonly": "Completed tasks are read-only. Reopen only when requested.", "rate_limited": "Too many requests. Try again later."}
		if message, ok := messages[business.Code]; ok {
			return value, &APIError{Code: business.Code, Message: message}
		}
		return value, &APIError{Code: "internal_error", Message: "Internal error. Please contact support."}
	}
	if response.StatusCode == 204 {
		return value, nil
	}
	if err := json.Unmarshal(data, &value); err != nil {
		return value, &APIError{Code: "invalid_response", Message: "The server returned an unsupported response. Check server and MCP versions."}
	}
	return value, nil
}
func (c *Client) Me(ctx context.Context) (api.UserOut, error) {
	value, err := Decode[api.UserOut](c.API.GetMe(ctx))
	if err != nil {
		return value, err
	}
	if value.Id == uuid.Nil {
		return value, &APIError{Code: "invalid_response", Message: "The server returned no account identity."}
	}
	return value, nil
}
func (c *Client) Tasks(ctx context.Context, filters api.GetTasksParams) ([]api.TaskOut, error) {
	return collect[api.TaskOut](ctx, func(limit, offset int) (*http.Response, error) {
		filters.Limit = &limit
		filters.Offset = &offset
		return c.API.GetTasks(ctx, &filters)
	})
}
func (c *Client) Boards(ctx context.Context) ([]api.BoardOut, error) {
	return collect[api.BoardOut](ctx, func(limit, offset int) (*http.Response, error) {
		return c.API.GetBoards(ctx, &api.GetBoardsParams{Limit: &limit, Offset: &offset})
	})
}
func (c *Client) Lists(ctx context.Context) ([]api.ListOut, error) {
	return collect[api.ListOut](ctx, func(limit, offset int) (*http.Response, error) {
		return c.API.GetLists(ctx, &api.GetListsParams{Limit: &limit, Offset: &offset})
	})
}
func (c *Client) Tags(ctx context.Context) ([]api.TagOut, error) {
	return collect[api.TagOut](ctx, func(limit, offset int) (*http.Response, error) {
		return c.API.GetTags(ctx, &api.GetTagsParams{Limit: &limit, Offset: &offset})
	})
}
func (c *Client) Blocks(ctx context.Context) ([]api.CalendarBlockOut, error) {
	value, err := Decode[api.GetCalendarBlocksOut](c.API.GetCalendarBlocks(ctx))
	return value.Items, err
}
func collect[T any](ctx context.Context, fetch func(int, int) (*http.Response, error)) ([]T, error) {
	result := []T{}
	for offset := 0; offset < 10000; {
		if err := ctx.Err(); err != nil {
			return nil, &APIError{Code: "cancelled", Message: "Request cancelled."}
		}
		page, err := Decode[struct {
			Items []T `json:"items"`
			Total int `json:"total"`
		}](fetch(100, offset))
		if err != nil {
			return nil, err
		}
		result = append(result, page.Items...)
		offset += len(page.Items)
		if offset >= page.Total {
			return result, nil
		}
		if len(page.Items) == 0 {
			return nil, &APIError{Code: "incomplete_response", Message: "The server returned an incomplete page. Retry before using these results."}
		}
	}
	return nil, &APIError{Code: "too_many_results", Message: "More than 10,000 items. Narrow the requested filters."}
}
