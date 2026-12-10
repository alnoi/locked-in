import Foundation
import LockedInDomain

@MainActor enum NoteAttachmentWriter {
  static func save(model: AppModel, taskID: UUID, commentID: UUID?, text: String,
    images: [NoteImage], saved: (CommentRecord?) -> Void) async throws {
    try NoteAttachmentRules.validate(images)
    var id = commentID
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if images.isEmpty && text.isEmpty {
      if let id { try await model.mutate(.deleteComment(id)) }
      saved(nil)
      return
    }
    var uploaded = Dictionary(uniqueKeysWithValues: images.filter { $0.data == nil }.map { ($0.id, $0) })
    let pending = images.filter { $0.data != nil }
    let steps: [NoteImage?] = pending.isEmpty ? [nil] : pending.map(Optional.some)
    for next in steps {
      let selected = images.compactMap { image in image.id == next?.id ? next : uploaded[image.id] }
      guard case .comment(let value) = try await model.mutate(.comment(id, taskID: taskID, text: text, images: selected)) else {
        throw TrackerError.notFound
      }
      id = value.id
      for image in value.images { uploaded[image.id] = image }
      saved(value)
    }
  }
}
