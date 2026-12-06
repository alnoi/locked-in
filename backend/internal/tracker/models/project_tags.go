package models

import "github.com/google/uuid"

type TaskTagSelection struct {
	CurrentOwnTagIDs       []uuid.UUID
	CurrentInheritedTagIDs []uuid.UUID
	ParentTagIDs           []uuid.UUID
	RequestedTagIDs        *[]uuid.UUID
	OwnTagIDs              *[]uuid.UUID
}
