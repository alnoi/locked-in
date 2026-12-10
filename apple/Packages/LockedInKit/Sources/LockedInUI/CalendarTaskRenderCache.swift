import Foundation
import LockedInDomain

final class CalendarTaskRenderData {
  let tasks: [TaskRecord]
  let unplanned: [TaskRecord]
  private let calendar: Calendar
  private var allDayByDate: [Date: [TaskRecord]] = [:]
  private var timedByDate: [Date: [TaskRecord]] = [:]
  private var placementsByDate: [Date: [TimelinePlacement]] = [:]

  init(tasks: [TaskRecord], ordered: [TaskRecord], currentIDs: Set<UUID>, showCompleted: Bool, calendar: Calendar) {
    self.tasks = tasks
    self.calendar = calendar
    unplanned = ordered.filter { !$0.hasPlanning && currentIDs.contains($0.id) && (showCompleted || !$0.completed) }
    for task in ordered {
      if task.plannedDate != nil, let date = task.plannedDay(calendar: calendar) {
        allDayByDate[date, default: []].append(task)
      }
      if let start = task.plannedAt {
        var date = calendar.startOfDay(for: start)
        let end = task.plannedEnd ?? start
        while true {
          timedByDate[date, default: []].append(task)
          guard let next = calendar.date(byAdding: .day, value: 1, to: date), next > date, next < end else { break }
          date = next
        }
      }
    }
  }
  func allDay(on date: Date) -> [TaskRecord] {
    allDayByDate[calendar.startOfDay(for: date)] ?? []
  }
  func timed(on date: Date) -> [TaskRecord] {
    timedByDate[calendar.startOfDay(for: date)] ?? []
  }
  func placements(on date: Date) -> [TimelinePlacement] {
    let key = calendar.startOfDay(for: date)
    if let cached = placementsByDate[key] { return cached }
    let result = TimelineLayout.placements(tasks: timedByDate[key] ?? [], day: key, calendar: calendar)
    placementsByDate[key] = result
    return result
  }
}

final class CalendarTaskRenderCache {
  private var sourceTasks: [TaskRecord] = []
  private var sourceOrder: [UUID] = []
  private var sourceListOrder: [UUID] = []
  private var sourceLists: [TaskList] = []
  private var search = ""
  private var showCompleted = false
  private var minute = 0
  private var cached: CalendarTaskRenderData?

  func value(tasks: [TaskRecord], order: [UUID], listOrder: [UUID], lists: [TaskList], search: String,
    showCompleted: Bool, calendar: Calendar, ordered: ([TaskRecord]) -> [TaskRecord],
    current: () -> [TaskRecord]) -> CalendarTaskRenderData {
    let minute = Int(Date.now.timeIntervalSinceReferenceDate / 60)
    let unchanged = cached != nil && sourceTasks == tasks && sourceOrder == order && sourceListOrder == listOrder
      && sourceLists == lists && self.search == search && self.showCompleted == showCompleted && self.minute == minute
    sourceTasks = tasks; sourceOrder = order; sourceListOrder = listOrder; sourceLists = lists
    if unchanged, let cached { return cached }
    self.search = search; self.showCompleted = showCompleted; self.minute = minute
    let filtered = TaskProjects.taskRecords(in: tasks).filter {
      !$0.isSkipped && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search))
    }
    let result = CalendarTaskRenderData(tasks: filtered, ordered: ordered(filtered), currentIDs: Set(current().map(\.id)),
      showCompleted: showCompleted, calendar: calendar)
    cached = result
    return result
  }
}
