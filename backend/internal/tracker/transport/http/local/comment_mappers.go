package local

import (
	"github.com/AlekSi/pointer"
	tracker_genapi "github.com/alnoi/locked-in/backend/generated/service/tracker"
	"github.com/alnoi/locked-in/backend/internal/tracker/models"
)

func mapCommentToOut(value models.Comment) tracker_genapi.CommentOut {
	images := make([]tracker_genapi.CommentImageOut, 0, len(value.Images))
	for _, image := range value.Images {
		images = append(images, tracker_genapi.CommentImageOut{Id: image.ID, ContentType: image.ContentType, FileName: image.FileName, ByteSize: image.ByteSize})
	}
	return tracker_genapi.CommentOut{Id: value.ID, CreatedAt: value.CreatedAt, UpdatedAt: value.UpdatedAt, TaskID: value.TaskID, Text: value.Text, Images: &images}
}
func mapCommentsToOut(value models.GetCommentsOut) tracker_genapi.GetCommentsOut {
	items := make([]tracker_genapi.CommentOut, 0, len(value.Items))
	for _, item := range value.Items {
		items = append(items, mapCommentToOut(item))
	}
	return tracker_genapi.GetCommentsOut{Items: items, Total: value.Total}
}
func mapCreateComment(value tracker_genapi.CreateCommentIn) (models.CreateCommentIn, error) {
	images, err := mapCommentImages(value.Images)
	if err != nil {
		return models.CreateCommentIn{}, err
	}
	in := models.CreateCommentIn{TaskID: value.TaskID, Text: value.Text, Images: images}
	if err := models.ValidateNote(in.Text, len(in.Images)); err != nil {
		return in, err
	}
	return in, nil
}
func mapUpdateComment(value tracker_genapi.UpdateCommentIn) (models.UpdateCommentIn, error) {
	in := models.UpdateCommentIn{Text: value.Text}
	if value.Images != nil {
		images, err := mapCommentImages(value.Images)
		if err != nil {
			return in, err
		}
		in.Images = &images
	}
	if in.Text != nil {
		if err := models.ValidateNoteText(*in.Text); err != nil {
			return in, err
		}
	}
	return in, nil
}

func mapCommentImages(values *[]tracker_genapi.CommentImageIn) ([]models.CommentImageInput, error) {
	images := make([]models.CommentImageInput, 0)
	if values != nil {
		for _, value := range *values {
			images = append(images, models.CommentImageInput{ID: value.Id, ContentType: pointer.Get(value.ContentType), FileName: pointer.Get(value.FileName), Data: pointer.Get(value.Data)})
		}
	}
	if err := models.ValidateCommentImages(images); err != nil {
		return nil, err
	}
	return images, nil
}
