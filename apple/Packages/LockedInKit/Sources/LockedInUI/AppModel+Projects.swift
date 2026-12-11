import Foundation
import LockedInDomain

extension AppModel {
  var orderedProjects: [ProjectRecord] {
    let records = Dictionary(uniqueKeysWithValues: snapshot.projects.map { ($0.id, $0) })
    return orderedTasks(snapshot.tasks).compactMap { records[$0.id] }
  }

  @discardableResult func saveProject(_ id: UUID?, input: ProjectInput) async throws -> UUID {
    var value: TaskInput
    if let id {
      guard let stored = snapshot.tasks.first(where: { $0.id == id }),
        TaskProjects.isProject(stored, in: snapshot.tasks) else { throw TrackerError.notFound }
      try CompletedTaskRules.validate(.task(id, TaskInput(stored)), in: snapshot)
      value = TaskInput(stored)
    } else { value = TaskInput() }
    value.title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
    value.tagIDs = input.tagIDs
    value.ownTagIDs = input.tagIDs
    value.isProject = true
    value.parentID = nil
    value.listID = nil
    value.plannedAt = nil
    value.plannedDate = nil
    value.durationMinutes = nil
    value.deadlineDate = input.deadlineDate
    value.deadlineAt = input.deadlineAt
    value.description = input.description
    value.reminderMode = ReminderMode.none
    value.reminderMinutesBefore = 0
    guard case .task(let project) = try await mutate(.task(id, value)) else { throw TrackerError.notFound }
    return project.id
  }
}
