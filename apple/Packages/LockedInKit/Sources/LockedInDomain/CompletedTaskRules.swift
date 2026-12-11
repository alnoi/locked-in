import Foundation

public enum CompletedTaskRules {
  public static func validate(_ change: Change, in snapshot: Snapshot) throws {
    var taskIDs = Set<UUID>()
    switch change {
    case .task(let id, let input):
      if let id { taskIDs.insert(id) }
      let existing = id.flatMap { taskID in snapshot.tasks.first(where: { $0.id == taskID }) }
      if existing?.parentID != input.parentID, let parentID = input.parentID {
        taskIDs.insert(parentID)
      }
    case .restore(.task(let record)):
      if let existing = snapshot.tasks.first(where: { $0.id == record.id }) {
        if existing.parentID != record.parentID, let parentID = record.parentID {
          taskIDs.insert(parentID)
        }
        if existing.completed, existing != record { taskIDs.insert(existing.id) }
      }
    case .restore(.comment(let record)):
      guard let existing = snapshot.comments.first(where: { $0.id == record.id }) else { return }
      if existing.taskID == record.taskID && existing.text == record.text && existing.images == record.images
        && existing.createdAt == record.createdAt && existing.updatedAt == record.updatedAt { return }
      taskIDs.insert(existing.taskID)
      taskIDs.insert(record.taskID)
    case .comment(let id, let taskID, _, _):
      taskIDs.insert(taskID)
      if let id, let existing = snapshot.comments.first(where: { $0.id == id }) {
        taskIDs.insert(existing.taskID)
      }
    case .deleteComment(let id):
      if let existing = snapshot.comments.first(where: { $0.id == id }) {
        taskIDs.insert(existing.taskID)
      }
    case .recurrenceAction(let id, let action, _) where action != "deleteFuture":
      taskIDs.insert(id)
    default:
      return
    }
    if snapshot.tasks.contains(where: { $0.completed && taskIDs.contains($0.id) }) {
      throw TrackerError.conflict("Завершённую задачу нельзя изменять. Сначала верни её в работу.")
    }
  }
}
