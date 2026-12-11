package session

const createQuery = `-- createSession
INSERT INTO
  sessions (user_id, token_hash, expires_at)
VALUES
  (@user_id, @token_hash, @expires_at)
RETURNING
  id,
  user_id,
  expires_at`
const selectQuery = `-- getSessions
SELECT
  id,
  user_id,
  expires_at
FROM
  sessions
WHERE
  token_hash = @token_hash
  AND deleted_at IS NULL
  AND expires_at > now()`
const deleteQuery = `-- softDeleteSessions
UPDATE sessions
SET
  deleted_at = now()
WHERE
  id = @id
  AND user_id = @scope
  AND deleted_at IS NULL`

const getIntegrationTokensQuery = `-- getIntegrationTokens
SELECT
  user_id,
  created_at
FROM
  integration_tokens
WHERE
  (
    @user_id::uuid IS NOT NULL
    OR @token_hash::bytea IS NOT NULL
  )
  AND (
    @user_id::uuid IS NULL
    OR user_id = @user_id
  )
  AND (
    @token_hash::bytea IS NULL
    OR token_hash = @token_hash
  )`
const replaceIntegrationTokenQuery = `-- replaceIntegrationToken
INSERT INTO
  integration_tokens (user_id, token_hash)
VALUES
  (@user_id, @token_hash)
ON CONFLICT (user_id) DO UPDATE
SET
  token_hash = EXCLUDED.token_hash,
  created_at = now()
RETURNING
  user_id,
  created_at`
const deleteIntegrationTokenQuery = `-- deleteIntegrationToken
DELETE FROM integration_tokens
WHERE
  user_id = @user_id`
