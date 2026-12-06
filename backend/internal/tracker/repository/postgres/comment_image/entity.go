package comment_image

import "github.com/google/uuid"

type entity struct {
	ID          uuid.UUID `db:"id"`
	CommentID   uuid.UUID `db:"comment_id"`
	ContentType string    `db:"content_type"`
	FileName    string    `db:"file_name"`
	ByteSize    int       `db:"byte_size"`
	Data        []byte    `db:"data"`
}
