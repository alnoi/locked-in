import Foundation
import LockedInDomain

struct ProjectTaskDraft: Identifiable, Equatable {
  var id = UUID()
  var taskID: UUID?
  var input: TaskInput
  var completed = false
  init(input: TaskInput) { self.input = input }
  init(_ task: TaskRecord) {
    id = task.id
    taskID = task.id
    input = TaskInput(task)
    completed = task.completed
  }
}
struct ProjectDraftSelection: Identifiable {
  var id: UUID
}

struct ProjectNoteDraft: Identifiable, Equatable {
  var id = UUID()
  var commentID: UUID?
  var text: String
  var images: [NoteImage] = []
  init(text: String, images: [NoteImage] = []) { self.text = text; self.images = images }
  init(_ comment: CommentRecord) {
    id = comment.id
    commentID = comment.id
    text = comment.text
    images = comment.images
  }
}
