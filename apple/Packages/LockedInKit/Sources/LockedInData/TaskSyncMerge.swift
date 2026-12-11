import Foundation
import LockedInDomain

enum TaskSyncMerge {
  static func merging(local: TaskRecord, base: TaskRecord?, remote: TaskRecord?) -> TaskRecord {
    guard let base, let remote else { return local }
    var result = local
    func preserve<T: Equatable>(_ key: WritableKeyPath<TaskRecord, T>) {
      if local[keyPath: key] == base[keyPath: key] { result[keyPath: key] = remote[keyPath: key] }
    }
    preserve(\.title)
    preserve(\.description)
    preserve(\.listID)
    preserve(\.parentID)
    preserve(\.isProject)
    if local.deadlineDate == base.deadlineDate && local.deadlineAt == base.deadlineAt {
      result.deadlineDate = remote.deadlineDate
      result.deadlineAt = remote.deadlineAt
    }
    if local.plannedAt == base.plannedAt && local.plannedDate == base.plannedDate {
      result.plannedAt = remote.plannedAt
      result.plannedDate = remote.plannedDate
    }
    preserve(\.durationMinutes)
    preserve(\.reminderMode)
    preserve(\.reminderMinutesBefore)
    preserve(\.tagIDs)
    preserve(\.ownTagIDs)
    if local.completed == base.completed && local.completedAt == base.completedAt {
      result.completed = remote.completed
      result.completedAt = remote.completedAt
    }
    preserve(\.recurrence)
    result.createdAt = remote.createdAt
    return result
  }
}
