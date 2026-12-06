package models

import (
	"bytes"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"strings"
	"unicode/utf8"

	"github.com/alnoi/locked-in/backend/internal/app/apperr"
	"github.com/google/uuid"
)

const MaxCommentImages = 4
const MaxCommentImageBytes = 524288

func ValidateCommentImages(images []CommentImageInput) error {
	if len(images) > MaxCommentImages {
		return apperr.ErrInvalidAttachment()
	}
	seen := map[uuid.UUID]struct{}{}
	for _, value := range images {
		if value.ID == uuid.Nil {
			return apperr.ErrInvalidAttachment()
		}
		if _, exists := seen[value.ID]; exists {
			return apperr.ErrInvalidAttachment()
		}
		seen[value.ID] = struct{}{}
		if len(value.Data) == 0 {
			continue
		}
		if len(value.Data) > MaxCommentImageBytes || strings.TrimSpace(value.FileName) == "" || utf8.RuneCountInString(value.FileName) > 255 {
			return apperr.ErrInvalidAttachment()
		}
		configuration, format, err := image.DecodeConfig(bytes.NewReader(value.Data))
		if err != nil || configuration.Width <= 0 || configuration.Height <= 0 || configuration.Width > 8000 || configuration.Height > 8000 {
			return apperr.ErrInvalidAttachment()
		}
		if (format != "jpeg" && format != "png") || value.ContentType != "image/"+format {
			return apperr.ErrInvalidAttachment()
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
