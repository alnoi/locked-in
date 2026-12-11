package models

import (
	"time"

	"github.com/google/uuid"
)

type IntegrationToken struct {
	UserID    uuid.UUID
	CreatedAt time.Time
}
type IntegrationTokenStatus struct {
	Exists    bool
	CreatedAt *time.Time
}
type IssuedIntegrationToken struct {
	Token     string
	CreatedAt time.Time
}
type GetIntegrationTokensFilters struct {
	UserID    *uuid.UUID
	TokenHash []byte
}
type ReplaceIntegrationTokenIn struct {
	UserID    uuid.UUID
	TokenHash []byte
}
