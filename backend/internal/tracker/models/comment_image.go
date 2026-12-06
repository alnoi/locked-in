package models

import "github.com/google/uuid"

type CommentImage struct {
	ID          uuid.UUID
	CommentID   uuid.UUID
	ContentType string
	FileName    string
	ByteSize    int
}
type CommentImageInput struct {
	ID          uuid.UUID
	ContentType string
	FileName    string
	Data        []byte
}
type CommentImageData struct {
	Image CommentImage
	Data  []byte
}
type GetCommentImageIn struct {
	Scope     *uuid.UUID
	CommentID uuid.UUID
	ImageID   uuid.UUID
}
type GetCommentImagesFilters struct {
	Scope          *uuid.UUID
	CommentIDs     []uuid.UUID
	IncludeDeleted bool
}
type SetCommentImagesIn struct {
	Scope     *uuid.UUID
	CommentID uuid.UUID
	Images    []CommentImageInput
}
