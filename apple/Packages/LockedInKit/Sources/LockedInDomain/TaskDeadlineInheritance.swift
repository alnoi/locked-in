import Foundation

public enum TaskDeadlineInheritance {
  public static func constraining(_ input: TaskInput, to project: TaskInput, timeZone: String) -> TaskInput {
    guard project.deadlineDate != nil || project.deadlineAt != nil else { return input }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZone) ?? .gmt
    let deadline = boundary(input, calendar: calendar)
    guard let limit = boundary(project, calendar: calendar) else { return input }
    let later = deadline.map { $0 > limit || (input.deadlineAt != nil && project.deadlineDate != nil && $0 == limit) } ?? false
    guard (input.deadlineDate == nil && input.deadlineAt == nil) || later else { return input }
    var result = input
    result.deadlineDate = project.deadlineDate
    result.deadlineAt = project.deadlineAt
    if result.reminderMode == .alarm && result.plannedAt == nil && result.deadlineAt == nil {
      result.reminderMode = .notification
    }
    return result
  }
  public static func latestAllowedInstant(for project: TaskInput, timeZone: String) -> Date? {
    if let instant = project.deadlineAt { return instant }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: timeZone) ?? .gmt
    return boundary(project, calendar: calendar)?.addingTimeInterval(-0.001)
  }
  public static func resolving(_ input: TaskInput, in snapshot: Snapshot) -> TaskInput {
    guard let parent = snapshot.tasks.first(where: { $0.id == input.parentID }) else { return input }
    return constraining(input, to: TaskInput(parent), timeZone: snapshot.user.timeZone)
  }
  public static func refresh(_ tasks: inout [TaskRecord], timeZone: String, projectID: UUID? = nil) {
    let parents = Dictionary(uniqueKeysWithValues: tasks.filter { $0.parentID == nil }.map { ($0.id, TaskInput($0)) })
    for index in tasks.indices where !tasks[index].completed && (projectID == nil || tasks[index].parentID == projectID) {
      guard let parentID = tasks[index].parentID, let parent = parents[parentID] else { continue }
      let value = constraining(TaskInput(tasks[index]), to: parent, timeZone: timeZone)
      tasks[index].deadlineDate = value.deadlineDate
      tasks[index].deadlineAt = value.deadlineAt
      tasks[index].reminderMode = value.reminderMode
    }
  }
  private static func boundary(_ input: TaskInput, calendar: Calendar) -> Date? {
    if let instant = input.deadlineAt { return instant }
    guard let text = input.deadlineDate else { return nil }
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3,
      let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
    return calendar.date(byAdding: .day, value: 1, to: day)
  }
}
