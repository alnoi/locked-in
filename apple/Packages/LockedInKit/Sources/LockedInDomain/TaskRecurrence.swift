import Foundation
import CryptoKit

public enum RecurrenceMode: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
  case schedule, completion
  public var id: Self { self }
  public var title: String { self == .schedule ? "По расписанию" : "После выполнения" }
}
public enum RecurrenceFrequency: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
  case day, week, month, year
  public var id: Self { self }
  public var title: String {
    switch self { case .day: "День"; case .week: "Неделя"; case .month: "Месяц"; case .year: "Год" }
  }
  public var unit: String {
    switch self { case .day: "дн."; case .week: "нед."; case .month: "мес."; case .year: "г." }
  }
}
public struct RecurrenceRule: Codable, Hashable, Sendable {
  public var id: UUID
  public var mode: RecurrenceMode
  public var frequency: RecurrenceFrequency
  public var interval: Int
  public var weekdays: [Int]?
  public var startDate: String
  public var timeZone: String
  public var endDate: String?
  public var count: Int?
  public init(id: UUID = UUID(), startDate: String, timeZone: String) {
    self.id = id; self.startDate = startDate; self.timeZone = timeZone
    mode = .schedule; frequency = .day; interval = 1
  }
  public var calendar: Calendar {
    var result = Calendar(identifier: .gregorian)
    result.timeZone = TimeZone(identifier: timeZone) ?? .current
    return result
  }
  public func day(_ date: Date) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
  }
  public func date(_ string: String) -> Date {
    let c = string.split(separator: "-").compactMap { Int($0) }
    guard c.count == 3 else { return .now }
    return calendar.date(from: DateComponents(year: c[0], month: c[1], day: c[2], hour: 12)) ?? .now
  }
  public var summary: String {
    let single = [RecurrenceFrequency.day: "Каждый день", .week: "Каждую неделю", .month: "Каждый месяц", .year: "Каждый год"][frequency]!
    let cadence = interval == 1 ? single : "Каждые \(interval) \(frequency.unit)"
    if mode == .completion { return "Через \(interval) \(frequency.unit) после выполнения" }
    if frequency == .week, let weekdays, !weekdays.isEmpty {
      let names = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
      let days = weekdays.sorted().filter { (1...7).contains($0) }.map { names[$0 - 1] }.joined(separator: ", ")
      return interval == 1 ? days : "\(days) · \(interval) нед."
    }
    return cadence
  }
  public func occurrenceDate(_ index: Int) -> String {
    let anchor = date(startDate)
    if index == 0 { return startDate }
    let c = calendar
    switch frequency {
    case .day: return day(c.date(byAdding: .day, value: index * interval, to: anchor)!)
    case .month: return day(c.date(byAdding: .month, value: index * interval, to: anchor)!)
    case .year: return day(c.date(byAdding: .year, value: index * interval, to: anchor)!)
    case .week:
      let days = (weekdays ?? []).sorted()
      if days.isEmpty { return day(c.date(byAdding: .day, value: index * interval * 7, to: anchor)!) }
      let weekday = (c.component(.weekday, from: anchor) + 5) % 7 + 1
      let first = days.filter { $0 > weekday }
      let offset: Int
      if index <= first.count { offset = first[index - 1] - weekday }
      else {
        let n = index - first.count - 1
        offset = (n / days.count + 1) * interval * 7 + days[n % days.count] - weekday
      }
      return day(c.date(byAdding: .day, value: offset, to: anchor)!)
    }
  }
  public var normalized: RecurrenceRule {
    guard mode == .schedule, frequency == .week, let weekdays, !weekdays.isEmpty else { return self }
    let weekday = (calendar.component(.weekday, from: date(startDate)) + 5) % 7 + 1
    guard !weekdays.contains(weekday) else { return self }
    var result = self; result.startDate = occurrenceDate(1)
    return result
  }
  public func nextAfterCompletion(_ completed: Date) -> String {
    let component: Calendar.Component
    let amount: Int
    switch frequency {
    case .day: component = .day; amount = interval
    case .week: component = .day; amount = interval * 7
    case .month: component = .month; amount = interval
    case .year: component = .year; amount = interval
    }
    return day(calendar.date(byAdding: component, value: amount, to: completed)!)
  }
  public func allows(index: Int, date: String) -> Bool {
    (count == nil || index < count!) && (endDate == nil || date <= endDate!)
  }
  public func taskID(index: Int) -> UUID {
    let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
    var hash = Array(Insecure.SHA1.hash(data: Data(bytes + Array(String(index).utf8))).prefix(16))
    hash[6] = (hash[6] & 0x0f) | 0x50; hash[8] = (hash[8] & 0x3f) | 0x80
    return hash.withUnsafeBufferPointer { UUID(uuid: UnsafeRawPointer($0.baseAddress!).load(as: uuid_t.self)) }
  }
  public func shifted(_ template: TaskInput, to target: String) -> TaskInput {
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date(startDate)), to: calendar.startOfDay(for: date(target))).day ?? 0
    var result = template
    result.recurrence = nil; result.clearRecurrence = nil; result.recurrenceScope = nil
    if let value = template.plannedDate {
      result.plannedDate = day(calendar.date(byAdding: .day, value: days, to: date(value))!)
    }
    result.plannedAt = template.plannedAt.flatMap { calendar.date(byAdding: .day, value: days, to: $0) }
    result.deadlineAt = template.deadlineAt.flatMap { calendar.date(byAdding: .day, value: days, to: $0) }
    if let due = template.deadlineDate { result.deadlineDate = day(calendar.date(byAdding: .day, value: days, to: date(due))!) }
    return result
  }
}
public struct TaskRecurrence: Codable, Hashable, Sendable {
  public var seriesID: UUID
  public var rule: RecurrenceRule
  public var date: String
  public var index: Int
  public var skipped: Bool
  public var exception: Bool
  public var active: Bool
  public var template: TaskInput?
  public var completedAt: Date?
  public init(rule: RecurrenceRule, date: String, index: Int = 0, template: TaskInput? = nil) {
    seriesID = rule.id; self.rule = rule; self.date = date; self.index = index; self.template = template
    skipped = false; exception = false; active = true
  }
}
extension TaskRecord {
  public var isSkipped: Bool { !completed && recurrence?.skipped == true }
  public func isAvailable(now: Date = .now) -> Bool {
    guard !isSkipped else { return false }
    guard let recurrence, !completed else { return true }
    return isAvailable(on: recurrence.rule.day(now))
  }
  func isAvailable(on today: String) -> Bool {
    guard !isSkipped else { return false }
    guard let recurrence, !completed else { return true }
    var day = recurrence.date
    if recurrence.exception {
      if let plannedAt { day = min(day, recurrence.rule.day(plannedAt)) }
      if let plannedDate { day = min(day, plannedDate) }
      if let deadlineDate { day = min(day, deadlineDate) }
      if let deadlineAt { day = min(day, recurrence.rule.day(deadlineAt)) }
    }
    return day <= today
  }
}
