import Foundation

extension TaskRecord {
  public var hasPlanning: Bool { plannedAt != nil || plannedDate != nil }
  public var hasDate: Bool { hasPlanning || deadlineAt != nil || deadlineDate != nil }
  public func plannedDay(calendar: Calendar = .current) -> Date? {
    if let plannedAt { return calendar.startOfDay(for: plannedAt) }
    guard let plannedDate else { return nil }
    return TaskPlanning.date(plannedDate, calendar: calendar)
  }
}

extension TaskInput {
  public var hasPlanning: Bool { plannedAt != nil || plannedDate != nil }
  public var hasDate: Bool { hasPlanning || deadlineAt != nil || deadlineDate != nil }
}

public enum TaskPlanning {
  public static func date(_ key: String, calendar: Calendar = .current) -> Date? {
    let parts = key.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3,
      let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
      WidgetAgenda.dayKey(date, calendar: calendar) == key else { return nil }
    return calendar.startOfDay(for: date)
  }
}
