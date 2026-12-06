package models_test

import (
	"testing"

	"github.com/alnoi/locked-in/backend/internal/tracker/models"
	"github.com/google/uuid"
)

func TestNoteFileValidation(t *testing.T) {
	tests := []struct {
		name, contentType, fileName string
		data                        []byte
		valid                       bool
	}{
		{"pdf", "application/pdf", "document.pdf", []byte("%PDF-1.7"), true},
		{"unknown_file", "application/octet-stream", "file.unknown", []byte{0, 1, 2}, true},
		{"empty_file", "text/plain", "empty.txt", []byte{}, true},
		{"invalid_mime", "bad\r\nHeader: value", "x.txt", []byte("text"), false},
		{"path_name", "text/plain", "../x.txt", []byte("text"), false},
		{"fake_image", "image/png", "x.png", []byte("text"), false},
		{"oversize", "application/octet-stream", "x.bin", make([]byte, models.MaxCommentImageBytes+1), false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := models.ValidateCommentImages([]models.CommentImageInput{{ID: uuid.New(), ContentType: test.contentType, FileName: test.fileName, Data: test.data}})
			if (err == nil) != test.valid {
				t.Fatalf("valid=%v error=%v", test.valid, err)
			}
		})
	}
}

func TestNoteFileTotalSize(t *testing.T) {
	for _, test := range []struct {
		name  string
		sizes []int
		valid bool
	}{
		{"maximum", []int{models.MaxCommentImageBytes, models.MaxCommentImageBytes, models.MaxCommentImageBytes, models.MaxCommentImageBytes, models.MaxCommentImageBytes}, true},
		{"above_total", []int{models.MaxStoredCommentImageBytes, models.MaxStoredCommentImageBytes, models.MaxCommentImageBytes, 1}, false},
		{"above_file", []int{models.MaxStoredCommentImageBytes + 1}, false},
	} {
		t.Run(test.name, func(t *testing.T) {
			values := make([]models.CommentImage, len(test.sizes))
			for i, size := range test.sizes {
				values[i].ByteSize = size
			}
			err := models.ValidateCommentImageSizes(values)
			if (err == nil) != test.valid {
				t.Fatalf("valid=%v error=%v", test.valid, err)
			}
		})
	}
}
