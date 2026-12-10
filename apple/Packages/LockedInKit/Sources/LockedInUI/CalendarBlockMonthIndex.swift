import Foundation
import LockedInDomain

final class CalendarBlockMonthIndex {
  private var blocks: [CalendarBlockRecord] = []
  private var days: [Date: [CalendarBlockRecord]] = [:]
  func records(_ blocks: [CalendarBlockRecord], on date: Date, calendar: Calendar) -> [CalendarBlockRecord] {
    if self.blocks != blocks { days.removeAll() }
    self.blocks = blocks
    let key = calendar.startOfDay(for: date)
    if let cached = days[key] { return cached }
    var seen = Set<UUID>()
    let records = CalendarBlocks.occurrences(in: blocks, on: key, calendar: calendar).compactMap { occurrence in
      seen.insert(occurrence.block.id).inserted ? occurrence.block : nil
    }
    days[key] = records
    return records
  }
}
