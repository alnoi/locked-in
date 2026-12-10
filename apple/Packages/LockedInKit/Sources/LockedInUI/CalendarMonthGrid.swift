import LockedInDomain
import SwiftUI

enum CalendarDisplayMode: String { case day, week, month }

struct CalendarMonthGrid: View {
  var day: Date
  var tasks: [TaskRecord]
  var blocks: [CalendarBlockRecord]
  var tags: [TagRecord]
  var pendingIDs: Set<UUID>
  var navigationID: UUID
  var ready: (Date) -> Void
  var visibleMonthChanged: (Date) -> Void
  var select: (Date) -> Void
  @State private var blockIndex = CalendarBlockMonthIndex()
  @State private var months: [Date]
  @State private var weeks: [Date]
  @State private var visibleWeeks: Set<Date>
  @State private var reportedMonth: Date
  @State private var readyToReport = false
  @State private var initialPresentationReady = false
  @State private var presentationWeek: Date?
  @State private var tasksByDay: [Date: [TaskRecord]] = [:]
  @State private var datesByWeek: [Date: [Date]] = [:]
  @State private var monthWeightsByWeek: [Date: [Date: Int]] = [:]
  @State private var labelsByDay: [Date: CalendarMonthDayLabels] = [:]
  @State private var rowHeight: CGFloat?
  @State private var pinchStart: CGFloat?
  @GestureState private var magnifying = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  private let calendar = Calendar.current

  init(day: Date, tasks: [TaskRecord], blocks: [CalendarBlockRecord] = [], tags: [TagRecord], pendingIDs: Set<UUID>, navigationID: UUID,
    ready: @escaping (Date) -> Void = { _ in }, visibleMonthChanged: @escaping (Date) -> Void, select: @escaping (Date) -> Void) {
    self.day = day
    self.tasks = tasks
    self.blocks = blocks
    self.tags = tags
    self.pendingIDs = pendingIDs
    self.navigationID = navigationID
    self.ready = ready
    self.visibleMonthChanged = visibleMonthChanged
    self.select = select
    let calendar = Calendar.current
    let month = calendar.dateInterval(of: .month, for: day)!.start
    let loadedMonths = (-6...6).compactMap { calendar.date(byAdding: .month, value: $0, to: month) }
    let loadedWeeks = Self.makeWeeks(months: loadedMonths, calendar: calendar)
    let nearbyStart = calendar.date(byAdding: .month, value: -1, to: month)!
    let nearbyEnd = calendar.date(byAdding: .month, value: 2, to: month)!
    _months = State(initialValue: loadedMonths)
    _weeks = State(initialValue: loadedWeeks)
    _visibleWeeks = State(initialValue: Set(loadedWeeks.filter { $0 >= nearbyStart && $0 < nearbyEnd }))
    _reportedMonth = State(initialValue: month)
  }
  var body: some View {
    GeometryReader { geometry in
      let minimumHeight = min(132, max(76, (geometry.size.height - 64) / 6))
      let cellHeight = max(minimumHeight, rowHeight ?? minimumHeight)
      let sections = weeks.enumerated().map { index, week in
        CalendarMonthSection(id: week, minY: 8 + CGFloat(index) * cellHeight, height: cellHeight)
      }
      VStack(spacing: 0) {
        HStack(spacing: 0) {
          ForEach(["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"], id: \.self) { weekday in
            Text(weekday).font(.caption.weight(.medium)).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity).padding(.vertical, 7)
          }
        }
        ScrollViewReader { proxy in
          ScrollView(.vertical) {
            VStack(spacing: 0) {
              ForEach(sections) { section in
                ZStack(alignment: .topLeading) {
                  if visibleWeeks.contains(section.id) { weekRow(section.id, height: cellHeight) }
                }.frame(maxWidth: .infinity).frame(height: cellHeight, alignment: .topLeading)
                  .clipped().id(section.id)
              }
            }
            .background(Color.primary.opacity(colorScheme == .light ? 0.02 : 0.025))
            .overlay { gridLines(rows: weeks.count, height: cellHeight) }
            .padding(.vertical, 8)
            .background {
              CalendarMonthScrollObserver(sections: sections, viewportHeight: max(1, geometry.size.height - 30),
                navigationID: navigationID, preservePosition: readyToReport, zooming: magnifying || pinchStart != nil) { viewport in
                updateViewport(viewport, sections: sections)
              }.allowsHitTesting(false)
            }
          }
          .coordinateSpace(name: "trackit.month-scroll")
          .scrollDisabled(magnifying)
          .task(id: navigationID) { @MainActor in
            let wasReady = readyToReport
            readyToReport = false
            let month = calendar.dateInterval(of: .month, for: day)!.start
            let middle = calendar.date(byAdding: .day, value: 14, to: month)!
            let week = Self.weekStart(containing: middle, calendar: calendar)
            presentationWeek = week
            extend(around: month)
            if let target = sections.first(where: { $0.id == week }) {
              let viewportHeight = max(1, geometry.size.height - 30)
              let center = target.minY + target.height / 2
              let lower = center - viewportHeight * 2.5
              let upper = center + viewportHeight * 2.5
              visibleWeeks = Set(sections.filter { $0.maxY >= lower && $0.minY <= upper }.map(\.id))
            } else { visibleWeeks.insert(week) }
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(wasReady && !reduceMotion ? .easeInOut(duration: 0.28) : nil) {
              proxy.scrollTo(week, anchor: .center)
            }
            readyToReport = true
          }
          .simultaneousGesture(MagnifyGesture(minimumScaleDelta: 0.001)
            .updating($magnifying) { _, active, _ in active = true }
            .onChanged { value in
              var transaction = Transaction(); transaction.disablesAnimations = true
              withTransaction(transaction) {
                if pinchStart == nil {
                  pinchStart = cellHeight
                  let nearby = visibleWeeks.flatMap { week in
                    (-1...1).compactMap { calendar.date(byAdding: .day, value: $0 * 7, to: week) }
                  }
                  visibleWeeks.formUnion(nearby)
                }
                rowHeight = min(180, max(minimumHeight, (pinchStart ?? cellHeight) * value.magnification))
              }
            }
            .onEnded { _ in finishMagnification() })
          .onChange(of: magnifying) { _, active in
            if !active { finishMagnification() }
          }
        }
      }
    }
    .opacity(initialPresentationReady ? 1 : 0)
    .allowsHitTesting(initialPresentationReady)
    .accessibilityHidden(!initialPresentationReady)
    .onChange(of: tasks) { _, _ in refreshTasksByDay() }
    .onChange(of: months, initial: true) { _, _ in refreshWeekData() }
  }
  private static func weekStart(containing date: Date, calendar: Calendar) -> Date {
    let date = calendar.startOfDay(for: date)
    let leading = (calendar.component(.weekday, from: date) + 5) % 7
    return calendar.date(byAdding: .day, value: -leading, to: date)!
  }
  private static func makeWeeks(months: [Date], calendar: Calendar) -> [Date] {
    guard let first = months.first, let last = months.last,
      let end = calendar.date(byAdding: .month, value: 1, to: last) else { return [] }
    let start = weekStart(containing: first, calendar: calendar)
    let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
    return (0..<((days + 6) / 7)).compactMap { calendar.date(byAdding: .day, value: $0 * 7, to: start) }
  }
  private func weekDates(_ week: Date) -> [Date] {
    datesByWeek[week] ?? (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week) }
  }
  private func refreshWeekData() {
    let next = Self.makeWeeks(months: months, calendar: calendar)
    datesByWeek = Dictionary(uniqueKeysWithValues: next.map { week in
      (week, (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week) })
    })
    let dates = Set(datesByWeek.values.flatMap { $0 })
    labelsByDay = Dictionary(uniqueKeysWithValues: dates.map { ($0, labelsByDay[$0] ?? CalendarMonthDayLabels($0)) })
    monthWeightsByWeek = datesByWeek.mapValues { dates in
      dates.reduce(into: [Date: Int]()) { result, date in
        if let month = labelsByDay[date]?.monthStart { result[month, default: 0] += 1 }
      }
    }
    weeks = next
    refreshTasksByDay()
  }
  private func refreshTasksByDay() {
    let dates = Set(datesByWeek.values.flatMap { $0 })
    tasksByDay = Dictionary(uniqueKeysWithValues: dates.map { date in
      (date, tasks.filter { $0.plannedDate != nil && $0.plannedDay(calendar: calendar) == calendar.startOfDay(for: date) }
        + TimelineLayout.placements(tasks: tasks, day: date).map(\.task))
    })
  }
  private func updateViewport(_ viewport: CGRect, sections: [CalendarMonthSection]) {
    guard readyToReport, viewport.height > 0, !magnifying, pinchStart == nil else { return }
    let firstPresentation = !initialPresentationReady
    if firstPresentation {
      guard let target = sections.first(where: { $0.id == presentationWeek }),
        abs(viewport.midY - (target.minY + target.height / 2)) < 4 else { return }
    }
    // Keep a render window until the viewport approaches its edges. A one-row
    // scroll should not insert/remove views throughout the entire calendar.
    let rendered = sections.filter { visibleWeeks.contains($0.id) }
    let margin = viewport.height * 0.6
    if firstPresentation || rendered.first.map({ viewport.minY < $0.minY + margin }) != false ||
      rendered.last.map({ viewport.maxY > $0.maxY - margin }) != false {
      let expanded = viewport.insetBy(dx: 0, dy: -viewport.height * 2)
      let visible = Set(sections.filter { $0.maxY >= expanded.minY && $0.minY <= expanded.maxY }.map(\.id))
      if visible != visibleWeeks { visibleWeeks = visible }
    }
    var scores: [Date: CGFloat] = [:]
    for section in sections where section.maxY > viewport.minY && section.minY < viewport.maxY {
      let overlap = min(section.maxY, viewport.maxY) - max(section.minY, viewport.minY)
      for (month, weight) in monthWeightsByWeek[section.id, default: [:]] {
        scores[month, default: 0] += overlap * CGFloat(weight)
      }
    }
    if let candidate = scores.max(by: { $0.value < $1.value })?.key,
      candidate != reportedMonth,
      scores[candidate, default: 0] > scores[reportedMonth, default: 0] + viewport.height * 0.21 {
      reportedMonth = candidate
      extend(around: candidate)
      if !firstPresentation, !calendar.isDate(candidate, equalTo: day, toGranularity: .month) {
        visibleMonthChanged(candidate)
      }
    }
    if firstPresentation {
      var transaction = Transaction(); transaction.disablesAnimations = true
      withTransaction(transaction) { initialPresentationReady = true }
      ready(reportedMonth)
    }
  }
  private func finishMagnification() {
    guard pinchStart != nil else { return }
    var transaction = Transaction(); transaction.disablesAnimations = true
    withTransaction(transaction) { pinchStart = nil }
  }
  private func extend(around month: Date) {
    guard let first = months.first, let last = months.last else { return }
    let nearStart = calendar.date(byAdding: .month, value: 2, to: first)!
    let nearEnd = calendar.date(byAdding: .month, value: -2, to: last)!
    let lower = month <= nearStart ? min(first, calendar.date(byAdding: .month, value: -6, to: month)!) : first
    let upper = month >= nearEnd ? max(last, calendar.date(byAdding: .month, value: 6, to: month)!) : last
    guard lower != first || upper != last else { return }
    let count = calendar.dateComponents([.month], from: lower, to: upper).month ?? 0
    var transaction = Transaction(); transaction.disablesAnimations = true
    withTransaction(transaction) {
      months = (0...count).compactMap { calendar.date(byAdding: .month, value: $0, to: lower) }
    }
  }
  private func weekRow(_ week: Date, height: CGFloat) -> some View {
    let dates = weekDates(week)
    return GeometryReader { geometry in
      HStack(spacing: 0) {
        ForEach(dates, id: \.self) { date in
          calendarDay(date, height: height)
            .frame(width: geometry.size.width / 7, height: height).clipped()
        }
      }
    }.frame(height: height)
  }
  private func gridLines(rows: Int, height: CGFloat) -> some View {
    GeometryReader { geometry in
      Path { path in
        for column in 0...7 {
          let x = min(geometry.size.width - 0.5, max(0.5, CGFloat(column) * geometry.size.width / 7))
          path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: geometry.size.height))
        }
        for row in 0...rows {
          let y = min(geometry.size.height - 0.5, max(0.5, CGFloat(row) * height))
          path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: geometry.size.width, y: y))
        }
      }.stroke(Color.primary.opacity(colorScheme == .light ? 0.16 : 0.12), lineWidth: 0.5)
    }.allowsHitTesting(false)
  }
  private func calendarDay(_ date: Date, height: CGFloat) -> some View {
    let items = tasksByDay[date, default: []]
    let labels = labelsByDay[date] ?? CalendarMonthDayLabels(date)
    let titleLimit = height >= 104 ? max(1, Int((height - 48) / 20)) : nil
    return Button { if !magnifying && pinchStart == nil { select(date) } } label: {
      CalendarMonthDayContent(labels: labels, current: labels.monthStart == reportedMonth,
        today: calendar.isDateInToday(date), inactiveDateOpacity: colorScheme == .dark ? 0.30 : 0.46,
        items: items, blocks: blockIndex.records(blocks, on: date, calendar: calendar), tags: tags, pendingIDs: pendingIDs, titleLimit: titleLimit)
        .equatable().frame(height: height, alignment: .topLeading)
        .contentShape(Rectangle()).clipped()
    }.buttonStyle(.plain).accessibilityLabel(labels.accessibility + ", \(items.count) задач")
  }
}
