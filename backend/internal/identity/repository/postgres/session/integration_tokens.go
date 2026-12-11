package session

import (
	"context"
	"fmt"

	"github.com/alnoi/locked-in/backend/internal/identity/models"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

func (r *Repository) GetIntegrationTokens(ctx context.Context, in models.GetIntegrationTokensFilters) ([]models.IntegrationToken, error) {
	rows, err := r.getter.Get(ctx).Query(ctx, getIntegrationTokensQuery, pgx.NamedArgs{"user_id": in.UserID, "token_hash": in.TokenHash})
	if err != nil {
		return nil, fmt.Errorf("GetIntegrationTokens: %w", err)
	}
	values, err := pgx.CollectRows(rows, pgx.RowToStructByName[integrationTokenEntity])
	if err != nil {
		return nil, fmt.Errorf("GetIntegrationTokens: %w", err)
	}
	result := make([]models.IntegrationToken, 0, len(values))
	for _, v := range values {
		result = append(result, integrationTokenToModel(v))
	}
	return result, nil
}
func (r *Repository) ReplaceIntegrationToken(ctx context.Context, in *models.ReplaceIntegrationTokenIn) (models.IntegrationToken, error) {
	rows, err := r.getter.Get(ctx).Query(ctx, replaceIntegrationTokenQuery, pgx.NamedArgs{"user_id": in.UserID, "token_hash": in.TokenHash})
	if err != nil {
		return models.IntegrationToken{}, fmt.Errorf("ReplaceIntegrationToken: %w", err)
	}
	value, err := pgx.CollectOneRow(rows, pgx.RowToStructByName[integrationTokenEntity])
	if err != nil {
		return models.IntegrationToken{}, fmt.Errorf("ReplaceIntegrationToken: %w", err)
	}
	return integrationTokenToModel(value), nil
}
func (r *Repository) DeleteIntegrationToken(ctx context.Context, userID *uuid.UUID) error {
	if _, err := r.getter.Get(ctx).Exec(ctx, deleteIntegrationTokenQuery, pgx.NamedArgs{"user_id": userID}); err != nil {
		return fmt.Errorf("DeleteIntegrationToken: %w", err)
	}
	return nil
}
