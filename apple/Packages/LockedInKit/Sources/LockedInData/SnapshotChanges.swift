import Foundation
import LockedInDomain

extension Snapshot {
  public mutating func receive(_ result: ChangeResult) {
    TaskTagInheritance.refresh(&tasks)
    switch result {
    case .task(let record):
      var previous = tasks.first { $0.id == record.id }
      if previous == nil, recurrenceExclusions?.contains(record.id) == true,
        record.recurrence?.rule.mode == .completion, !record.completed {
        previous = record; previous?.completed = true
      }
      recurrenceExclusions?.removeAll { $0 == record.id }
      tasks.removeAll { $0.id == record.id }
      tasks.append(record)
      reconcileRecurrences(changed: record, previous: previous)
    case .calendarBlock(let record):
      calendarBlocks.removeAll { $0.id == record.id }
      calendarBlocks.append(record)
    case .board(let record):
      boards.removeAll { $0.id == record.id }
      boards.append(record)
    case .list(let record):
      lists.removeAll { $0.id == record.id }
      lists.append(record)
    case .tag(let record):
      tags.removeAll { $0.id == record.id }
      tags.append(record)
    case .comment(let record):
      comments.removeAll { $0.id == record.id }
      comments.append(record)
    case .deleted(let kind, let id):
      switch kind {
      case .task:
        if let old = tasks.first(where: { $0.id == id }), old.recurrence != nil {
          if recurrenceExclusions == nil { recurrenceExclusions = [] }
          if recurrenceExclusions?.contains(id) != true { recurrenceExclusions?.append(id) }
          if !old.completed && old.recurrence?.rule.mode == .completion {
            var completed = old; completed.completed = true; completed.updatedAt = .now
            reconcileRecurrences(changed: completed, previous: old)
          }
        }
        tasks.removeAll { $0.id == id }
        comments.removeAll { $0.taskID == id }
      case .calendarBlock: calendarBlocks.removeAll { $0.id == id }
      case .board: boards.removeAll { $0.id == id }
      case .list:
        lists.removeAll { $0.id == id }
        for index in tasks.indices where tasks[index].listID == id {
          tasks[index].listID = nil
          tasks[index].updatedAt = .now
        }
      case .tag: tags.removeAll { $0.id == id }
      case .comment: comments.removeAll { $0.id == id }
      }
    }
    TaskTagInheritance.refresh(&tasks)
    if case .task(let record) = result {
      TaskDeadlineInheritance.refresh(&tasks, timeZone: user.timeZone, projectID: record.parentID ?? record.id)
    }
  }
}
