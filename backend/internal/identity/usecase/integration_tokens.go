package usecase

import (
	"context"

	"github.com/alnoi/locked-in/backend/internal/identity/domain"
	"github.com/alnoi/locked-in/backend/internal/identity/models"
	"github.com/google/uuid"
)

func (u *UseCase) GetIntegrationToken(ctx context.Context, scope *uuid.UUID) (models.IntegrationTokenStatus, error) {
	tokens, err := u.sessions.GetIntegrationTokens(ctx, models.GetIntegrationTokensFilters{UserID: scope})
	if err != nil {
		return models.IntegrationTokenStatus{}, err
	}
	if len(tokens) == 0 {
		return models.IntegrationTokenStatus{}, nil
	}
	return models.IntegrationTokenStatus{Exists: true, CreatedAt: &tokens[0].CreatedAt}, nil
}
func (u *UseCase) RotateIntegrationToken(ctx context.Context, scope *uuid.UUID) (models.IssuedIntegrationToken, error) {
	token, err := domain.NewToken()
	if err != nil {
		return models.IssuedIntegrationToken{}, err
	}
	value, err := u.sessions.ReplaceIntegrationToken(ctx, &models.ReplaceIntegrationTokenIn{UserID: *scope, TokenHash: token.Hash})
	if err != nil {
		return models.IssuedIntegrationToken{}, err
	}
	return models.IssuedIntegrationToken{Token: token.Raw, CreatedAt: value.CreatedAt}, nil
}
func (u *UseCase) RevokeIntegrationToken(ctx context.Context, scope *uuid.UUID) error {
	return u.sessions.DeleteIntegrationToken(ctx, scope)
}
