import Foundation
import LockedInDomain

final class CalendarBlockOverlapCache {
  private var blocks: [CalendarBlockRecord] = []
  private var calendar: Calendar?
  private var cached: CalendarBlockOverlapData?

  func value(blocks: [CalendarBlockRecord], calendar: Calendar) -> CalendarBlockOverlapData {
    if let cached, self.blocks == blocks, self.calendar == calendar { return cached }
    self.blocks = blocks
    self.calendar = calendar
    let data = CalendarBlockOverlapData(blocks: blocks, calendar: calendar)
    cached = data
    return data
  }
}

final class CalendarBlockOverlapData {
  private let blocks: [CalendarBlockRecord]
  private let calendar: Calendar
  private var intervalsByDay: [Date: [Range<Double>]] = [:]

  init(blocks: [CalendarBlockRecord], calendar: Calendar) {
    self.blocks = blocks
    self.calendar = calendar
  }

  func overlaps(_ placement: TimelinePlacement, on date: Date) -> Bool {
    let start = placement.startMinute
    let end = min(1440, start + max(1, placement.durationMinutes))
    return intervals(on: calendar.startOfDay(for: date)).contains {
      start < $0.upperBound && end > $0.lowerBound
    }
  }

  private func intervals(on day: Date) -> [Range<Double>] {
    if let cached = intervalsByDay[day] { return cached }
    guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
    // Match the visible wall-clock coordinates used by both timeline layers.
    let result = CalendarBlocks.occurrences(in: blocks, on: day, calendar: calendar).map { occurrence in
      let start = minute(max(day, occurrence.start))
      let clippedEnd = min(dayEnd, occurrence.end)
      let end = clippedEnd == dayEnd ? 1440 : minute(clippedEnd)
      return start..<min(1440, max(start + 1, end))
    }
    intervalsByDay[day] = result
    return result
  }

  private func minute(_ date: Date) -> Double {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
  }
}
