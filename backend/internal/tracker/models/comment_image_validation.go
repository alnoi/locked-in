package models

import (
	"bytes"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"mime"
	"strings"
	"unicode/utf8"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/google/uuid"
)

const MaxCommentImages = 5
const MaxCommentImageBytes = 5 * 1024 * 1024
const MaxStoredCommentImageBytes = 10 * 1024 * 1024
const MaxCommentImagesTotalBytes = 25 * 1024 * 1024

func ValidateCommentImages(images []CommentImageInput) error {
	if len(images) > MaxCommentImages {
		return apperr.ErrInvalidAttachment()
	}
	seen := map[uuid.UUID]struct{}{}
	total := 0
	for _, value := range images {
		if value.ID == uuid.Nil {
			return apperr.ErrInvalidAttachment()
		}
		if _, exists := seen[value.ID]; exists {
			return apperr.ErrInvalidAttachment()
		}
		seen[value.ID] = struct{}{}
		if value.Data == nil {
			continue
		}
		total += len(value.Data)
		if total > MaxCommentImagesTotalBytes {
			return apperr.ErrInvalidAttachment()
		}
		if len(value.Data) > MaxCommentImageBytes || strings.TrimSpace(value.FileName) == "" || utf8.RuneCountInString(value.FileName) > 255 {
			return apperr.ErrInvalidAttachment()
		}
		mediaType, _, err := mime.ParseMediaType(value.ContentType)
		if err != nil || len(value.ContentType) > 255 || !strings.Contains(mediaType, "/") || strings.ContainsAny(value.FileName, "/\\\r\n") || strings.TrimSpace(value.FileName) == "." || strings.TrimSpace(value.FileName) == ".." {
			return apperr.ErrInvalidAttachment()
		}
		if mediaType == "image/jpeg" || mediaType == "image/png" {
			configuration, format, err := image.DecodeConfig(bytes.NewReader(value.Data))
			if err != nil || configuration.Width <= 0 || configuration.Height <= 0 || configuration.Width > 8000 || configuration.Height > 8000 || mediaType != "image/"+format {
				return apperr.ErrInvalidAttachment()
			}
		}
	}
	return nil
}
func ValidateNote(text string, imageCount int) error {
	if imageCount < 0 || imageCount > MaxCommentImages || utf8.RuneCountInString(text) > 20000 || (strings.TrimSpace(text) == "" && imageCount == 0) {
		return apperr.ErrValidation()
	}
	return nil
}

func ValidateNoteText(text string) error {
	if utf8.RuneCountInString(text) > 20000 {
		return apperr.ErrValidation()
	}
	return nil
}

func ValidateCommentImageSizes(images []CommentImage) error {
	total := 0
	for _, value := range images {
		if value.ByteSize < 0 || value.ByteSize > MaxStoredCommentImageBytes {
			return apperr.ErrInvalidAttachment()
		}
		total += value.ByteSize
	}
	if total > MaxCommentImagesTotalBytes {
		return apperr.ErrInvalidAttachment()
	}
	return nil
}
