import Foundation

public enum CalendarBlockKind: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
  case sleep, lunch, custom
  public var id: Self { self }
}

public struct CalendarBlockInput: Codable, Hashable, Sendable {
  public var id: UUID?
  public var title: String
  public var kind: CalendarBlockKind
  public var startsAt: Date
  public var durationMinutes: Int
  public var weekdays: [Int]
  public var timeZone: String
  public init(id: UUID? = nil, title: String, kind: CalendarBlockKind = .custom, startsAt: Date,
    durationMinutes: Int = 60, weekdays: [Int] = [], timeZone: String = TimeZone.current.identifier) {
    self.id = id; self.title = title; self.kind = kind; self.startsAt = startsAt
    self.durationMinutes = durationMinutes; self.weekdays = weekdays; self.timeZone = timeZone
  }
  public init(_ block: CalendarBlockRecord) {
    self.init(id: block.id, title: block.title, kind: block.kind, startsAt: block.startsAt,
      durationMinutes: block.durationMinutes, weekdays: block.weekdays, timeZone: block.timeZone)
  }
}

public struct CalendarBlockException: Codable, Hashable, Sendable {
  public var occurrenceDate: String
  public var startsAt: Date
  public var durationMinutes: Int
  public init(occurrenceDate: String, startsAt: Date, durationMinutes: Int) {
    self.occurrenceDate = occurrenceDate; self.startsAt = startsAt; self.durationMinutes = durationMinutes
  }
}

public struct CalendarBlockRecord: Codable, Identifiable, Hashable, Sendable {
  public var exceptions: [CalendarBlockException]?
  public var id: UUID
  public var title: String
  public var kind: CalendarBlockKind
  public var startsAt: Date
  public var durationMinutes: Int
  public var weekdays: [Int]
  public var timeZone: String
  public var createdAt: Date
  public var updatedAt: Date
  public init(id: UUID = UUID(), input: CalendarBlockInput, createdAt: Date = .now) {
    self.id = id; title = input.title; kind = input.kind; startsAt = input.startsAt
    durationMinutes = input.durationMinutes; weekdays = input.weekdays; timeZone = input.timeZone
    self.createdAt = createdAt; updatedAt = .now
  }
}

public struct CalendarBlockOccurrence: Identifiable, Hashable, Sendable {
  public let block: CalendarBlockRecord
  public let start: Date
  public let end: Date
  public let occurrenceDate: String
  public var id: String { block.id.uuidString + ":" + occurrenceDate }
  public init(block: CalendarBlockRecord, start: Date, end: Date, occurrenceDate: String? = nil) {
    self.block = block; self.start = start; self.end = end
    self.occurrenceDate = occurrenceDate ?? CalendarBlocks.dateKey(start, timeZone: block.timeZone)
  }
}

public enum CalendarBlocks {
  public static func validate(_ input: CalendarBlockInput) throws {
    guard !input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      input.title.count <= 200, (1...1440).contains(input.durationMinutes),
      input.startsAt.timeIntervalSince1970.isFinite, TimeZone(identifier: input.timeZone) != nil,
      input.weekdays.count <= 7, Set(input.weekdays).count == input.weekdays.count,
      input.weekdays.allSatisfy({ (1...7).contains($0) }) else {
      throw TrackerError.validation("Проверь название, время и дни повторения блока.")
    }
  }
  public static func occurrences(in blocks: [CalendarBlockRecord], on day: Date, calendar: Calendar = .current) -> [CalendarBlockOccurrence] {
    let start = calendar.startOfDay(for: day)
    guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
    return occurrences(in: blocks, from: start, to: end)
  }
  public static func occurrences(in blocks: [CalendarBlockRecord], from: Date, to: Date) -> [CalendarBlockOccurrence] {
    guard to > from else { return [] }
    var result: [CalendarBlockOccurrence] = []
    for block in blocks where (1...1440).contains(block.durationMinutes) {
      let duration = Double(block.durationMinutes) * 60
      if block.weekdays.isEmpty {
        let end = block.startsAt.addingTimeInterval(duration)
        if block.startsAt < to && end > from { result.append(CalendarBlockOccurrence(block: block, start: block.startsAt, end: end)) }
        continue
      }
      let local = localCalendar(block.timeZone)
      let clock = local.dateComponents([.hour, .minute, .second], from: block.startsAt)
      let baseDay = local.startOfDay(for: block.startsAt)
      var overrides: [String: CalendarBlockException] = [:]
      for value in block.exceptions ?? [] where isOccurrenceDate(value.occurrenceDate, in: block)
        && value.startsAt.timeIntervalSince1970.isFinite && (1...1440).contains(value.durationMinutes) {
        overrides[value.occurrenceDate] = value
      }
      var date = local.startOfDay(for: from.addingTimeInterval(-duration))
      while date < to {
        let weekday = (local.component(.weekday, from: date) + 5) % 7 + 1
        let key = WidgetAgenda.dayKey(date, calendar: local)
        if date >= baseDay, block.weekdays.contains(weekday), overrides[key] == nil,
          let start = local.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0,
            second: clock.second ?? 0, of: date, matchingPolicy: .nextTime, repeatedTimePolicy: .first) {
          let end = start.addingTimeInterval(duration)
          if start >= block.startsAt && start < to && end > from {
            result.append(CalendarBlockOccurrence(block: block, start: start, end: end, occurrenceDate: key))
          }
        }
        guard let next = local.date(byAdding: .day, value: 1, to: date), next > date else { break }
        date = next
      }
      for value in overrides.values {
        let end = value.startsAt.addingTimeInterval(Double(value.durationMinutes) * 60)
        if value.startsAt < to && end > from {
          result.append(CalendarBlockOccurrence(block: block, start: value.startsAt, end: end, occurrenceDate: value.occurrenceDate))
        }
      }
    }
    return result.sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
  }
  public static func dateKey(_ date: Date, timeZone: String) -> String {
    WidgetAgenda.dayKey(date, calendar: localCalendar(timeZone))
  }
  public static func isOccurrenceDate(_ key: String, in block: CalendarBlockRecord) -> Bool {
    let local = localCalendar(block.timeZone)
    guard !block.weekdays.isEmpty, let date = TaskPlanning.date(key, calendar: local),
      date >= local.startOfDay(for: block.startsAt) else { return false }
    let weekday = (local.component(.weekday, from: date) + 5) % 7 + 1
    return block.weekdays.contains(weekday)
  }
  public static func settingOccurrence(_ block: CalendarBlockRecord, occurrenceDate: String, startsAt: Date,
    durationMinutes: Int) throws -> CalendarBlockRecord {
    guard isOccurrenceDate(occurrenceDate, in: block), startsAt.timeIntervalSince1970.isFinite,
      (1...1440).contains(durationMinutes) else {
      throw TrackerError.validation("Проверь время и длительность блока.")
    }
    var result = block
    var values = (block.exceptions ?? []).filter { $0.occurrenceDate != occurrenceDate }
    values.append(CalendarBlockException(occurrenceDate: occurrenceDate, startsAt: startsAt, durationMinutes: durationMinutes))
    result.exceptions = values.sorted { $0.occurrenceDate < $1.occurrenceDate }
    result.updatedAt = .now
    return result
  }
  public static func resettingOccurrence(_ block: CalendarBlockRecord, occurrenceDate: String) throws -> CalendarBlockRecord {
    guard TaskPlanning.date(occurrenceDate, calendar: localCalendar(block.timeZone)) != nil else {
      throw TrackerError.validation("Некорректная дата блока.")
    }
    var result = block
    result.exceptions = (block.exceptions ?? []).filter { $0.occurrenceDate != occurrenceDate }
    result.updatedAt = .now
    return result
  }
  private static func localCalendar(_ timeZone: String) -> Calendar {
    var local = Calendar(identifier: .gregorian)
    local.timeZone = TimeZone(identifier: timeZone) ?? .current
    return local
  }
  public static func moving(_ block: CalendarBlockRecord, occurrenceStart: Date, to date: Date,
    durationMinutes: Int? = nil) -> CalendarBlockInput {
    var input = CalendarBlockInput(block)
    if let durationMinutes { input.durationMinutes = min(1440, max(1, durationMinutes)) }
    guard !block.weekdays.isEmpty else { input.startsAt = date; return input }
    var local = Calendar(identifier: .gregorian)
    local.timeZone = TimeZone(identifier: block.timeZone) ?? .current
    let delta = local.dateComponents([.day], from: local.startOfDay(for: occurrenceStart), to: local.startOfDay(for: date)).day ?? 0
    input.weekdays = Set(block.weekdays.map { (($0 - 1 + delta) % 7 + 7) % 7 + 1 }).sorted()
    let clock = local.dateComponents([.hour, .minute, .second], from: date)
    input.startsAt = local.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: clock.second ?? 0,
      of: block.startsAt, matchingPolicy: .nextTime, repeatedTimePolicy: .first) ?? block.startsAt
    return input
  }
}
