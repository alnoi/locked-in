import LockedInData
import LockedInDomain
import SwiftUI
import UniformTypeIdentifiers

struct CalendarBlocksLayer: View {
  @Bindable var model: AppModel
  let dates: [Date]
  let columnWidth: CGFloat
  let hourHeight: CGFloat
  let timelineFrame: CGRect
  var pageOffset: CGFloat = 0
  var interactive = true
  var dragChanged: (CGPoint?, Bool) -> Void = { _, _ in }
  var taskHover: (CGPoint?) -> Void = { _ in }
  var dropTask: (UUID, Date, Int, CGPoint) -> Void = { _, _, _, _ in }
  @State private var active: BlockDrag?
  @State private var editor: CalendarBlockRecord?
  @State private var occurrenceCache = CalendarBlockOccurrenceCache()
  private let calendar = Calendar.current
  private var layouts: [BlockLayout] {
    let occurrences = occurrenceCache.value(model.snapshot.calendarBlocks, dates: dates, calendar: calendar)
    return dates.enumerated().flatMap { index, date in
      (occurrences[date] ?? []).map { occurrence in
        BlockLayout(occurrence: occurrence, date: date, index: index,
          frame: frame(start: occurrence.start, end: occurrence.end, day: date, index: index))
      }
    }
  }
  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(layouts) { layout in
        CalendarTimeBlockTile(block: layout.occurrence.block,
          open: { editor = layout.occurrence.block },
          changed: { drag, resizing in update(layout, drag: drag, resizing: resizing) }, ended: finish, cancelled: cancel)
          .frame(width: layout.frame.width, height: layout.frame.height)
          .opacity(isSource(layout) ? 0.18 : 1)
          .offset(x: layout.frame.minX + pageOffset, y: layout.frame.minY)
          .onDrop(of: [UTType.text.identifier], delegate: CalendarTaskDropDelegate(enabled: interactive && model.canEdit,
            hover: { point in
              taskHover(CGPoint(x: timelineFrame.minX + layout.frame.minX + pageOffset + point.x,
                y: timelineFrame.minY + layout.frame.minY + point.y))
            }, exit: { taskHover(nil) }, accept: { id, point in
              let y = layout.frame.minY + point.y
              let hour = min(23, max(0, Int(y / hourHeight)))
              dropTask(id, layout.date, hour, CGPoint(x: point.x, y: y - CGFloat(hour) * hourHeight))
              taskHover(nil)
            }))
      }
      if let active {
        let proposed = proposal(active, snapped: active.settling)
        ForEach(dates.indices, id: \.self) { index in
          let date = dates[index]
          let end = proposed.start.addingTimeInterval(Double(proposed.duration) * 60)
          if let dayEnd = calendar.date(byAdding: .day, value: 1, to: date), proposed.start < dayEnd && end > date {
            let rect = frame(start: proposed.start, end: end, day: date, index: index)
            CalendarTimeBlockLabel(block: active.block)
              .frame(width: rect.width, height: rect.height, alignment: .topLeading)
              .background(CalendarBlockStyle.color(active.block.kind).opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
              .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(CalendarBlockStyle.color(active.block.kind).opacity(0.3)) }
              .opacity(0.58).offset(x: rect.minX, y: rect.minY).allowsHitTesting(false)
          }
        }
      }
    }.frame(width: 48 + columnWidth * CGFloat(dates.count), height: hourHeight * 24, alignment: .topLeading).allowsHitTesting(interactive)
      .sheet(item: $editor) { block in CalendarBlockEditor(model: model, block: block) }
      .onDisappear { dragChanged(nil, false) }
  }
  private func frame(start: Date, end: Date, day: Date, index: Int) -> CGRect {
    let dayEnd = calendar.date(byAdding: .day, value: 1, to: day)!
    let start = max(start, day), end = min(end, dayEnd)
    let parts = calendar.dateComponents([.hour, .minute], from: start)
    let endParts = calendar.dateComponents([.hour, .minute], from: end)
    let minute = CGFloat((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
    let endMinute = end == dayEnd ? 1440 : CGFloat((endParts.hour ?? 0) * 60 + (endParts.minute ?? 0))
    return CGRect(x: 48 + CGFloat(index) * columnWidth + 3, y: minute / 60 * hourHeight,
      width: max(1, columnWidth - 6), height: max(1, (endMinute - minute) / 60 * hourHeight))
  }
  private func isSource(_ layout: BlockLayout) -> Bool {
    guard let active, active.block.id == layout.occurrence.block.id else { return false }
    return layout.occurrence.occurrenceDate == active.occurrenceDate
  }
  private func update(_ layout: BlockLayout, drag: DragGesture.Value, resizing: Bool) {
    guard interactive, model.canEdit, active?.settling != true else { return }
    if active == nil {
      active = BlockDrag(block: layout.occurrence.block, start: layout.occurrence.start,
        occurrenceDate: layout.occurrence.occurrenceDate,
        duration: max(1, Int(layout.occurrence.end.timeIntervalSince(layout.occurrence.start) / 60)),
        sourceDate: layout.date, initialY: drag.startLocation.y - timelineFrame.minY,
        pointer: drag.location, resizing: resizing)
    }
    guard active?.block.id == layout.occurrence.block.id, active?.occurrenceDate == layout.occurrence.occurrenceDate else { return }
    active?.pointer = drag.location
    dragChanged(drag.location, resizing)
  }
  private func proposal(_ value: BlockDrag, snapped: Bool) -> (start: Date, duration: Int) {
    let point = CGPoint(x: value.pointer.x - timelineFrame.minX, y: value.pointer.y - timelineFrame.minY)
    var delta = Double((point.y - value.initialY) / hourHeight * 60)
    if snapped { delta = (delta / 15).rounded() * 15 }
    if value.resizing {
      return (value.start, min(1440, max(15, value.duration + Int(delta))))
    }
    let index = min(dates.count - 1, max(0, Int(floor((point.x - 48) / columnWidth))))
    let days = calendar.dateComponents([.day], from: value.sourceDate, to: dates[index]).day ?? 0
    let shifted = calendar.date(byAdding: .day, value: days, to: value.start) ?? value.start
    return (shifted.addingTimeInterval(delta * 60), value.duration)
  }
  private func finish() {
    guard var value = active, !value.settling else { return }
    value.settling = true
    withAnimation(.easeOut(duration: 0.12)) { active = value }
    dragChanged(nil, false)
    let proposed = proposal(value, snapped: true)
    let input = CalendarBlocks.moving(value.block, occurrenceStart: value.start, to: proposed.start, durationMinutes: proposed.duration)
    Task { @MainActor in
      do {
        if value.block.weekdays.isEmpty {
          try await model.mutate(.calendarBlock(value.block.id, input))
        } else {
          try await model.mutate(.calendarBlockOccurrence(value.block.id, occurrenceDate: value.occurrenceDate,
            startsAt: proposed.start, durationMinutes: proposed.duration))
        }
      }
      catch { model.errorMessage = UserFacingErrors.message(error) }
      withAnimation(.easeOut(duration: 0.12)) { active = nil }
    }
  }
  private func cancel() {
    guard active?.settling != true else { return }
    withAnimation(.easeOut(duration: 0.12)) { active = nil }
    dragChanged(nil, false)
  }
}

private struct BlockDrag {
  var block: CalendarBlockRecord
  var start: Date
  var occurrenceDate: String
  var duration: Int
  var sourceDate: Date
  var initialY: CGFloat
  var pointer: CGPoint
  var resizing: Bool
  var settling = false
}
private struct BlockLayout: Identifiable {
  var occurrence: CalendarBlockOccurrence
  var date: Date
  var index: Int
  var frame: CGRect
  var id: String { occurrence.id + ":" + String(index) }
}
private final class CalendarBlockOccurrenceCache {
  private var blocks: [CalendarBlockRecord] = []
  private var dates: [Date] = []
  private var cached: [Date: [CalendarBlockOccurrence]] = [:]
  func value(_ blocks: [CalendarBlockRecord], dates: [Date], calendar: Calendar) -> [Date: [CalendarBlockOccurrence]] {
    let unchanged = self.blocks == blocks && self.dates == dates
    self.blocks = blocks; self.dates = dates
    if unchanged { return cached }
    cached = Dictionary(uniqueKeysWithValues: dates.map { ($0, CalendarBlocks.occurrences(in: blocks, on: $0, calendar: calendar)) })
    return cached
  }
}
private struct CalendarTimeBlockLabel: View {
  var block: CalendarBlockRecord
  var body: some View {
    Label(block.title, systemImage: CalendarBlockStyle.symbol(block.kind))
      .font(.caption.weight(.medium)).foregroundStyle(CalendarBlockStyle.color(block.kind).opacity(0.8))
      .lineLimit(1).padding(.horizontal, 8).padding(.top, 5)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
  }
}
private struct CalendarTimeBlockTile: View {
  @Environment(\.isEnabled) private var enabled
  var block: CalendarBlockRecord
  var open: () -> Void
  var changed: (DragGesture.Value, Bool) -> Void
  var ended: () -> Void
  var cancelled: () -> Void
  @GestureState private var tracking = false
  private func drag(resizing: Bool) -> some Gesture {
    #if os(iOS)
    LongPressGesture(minimumDuration: 0.3, maximumDistance: 10)
      .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
      .updating($tracking) { value, state, _ in if case .second(true, _) = value { state = true } }
      .onChanged { value in if case .second(true, let drag?) = value { changed(drag, resizing) } }
      .onEnded { value in if case .second(true, _) = value { ended() } }
    #else
    DragGesture(minimumDistance: 3, coordinateSpace: .global)
      .updating($tracking) { _, state, _ in state = true }
      .onChanged { changed($0, resizing) }.onEnded { _ in ended() }
    #endif
  }
  var body: some View {
    CalendarTimeBlockLabel(block: block)
      .background(CalendarBlockStyle.color(block.kind).opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
      .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(CalendarBlockStyle.color(block.kind).opacity(0.14)) }
      .contentShape(Rectangle()).onTapGesture(perform: open)
      .gesture(drag(resizing: false), including: enabled ? .all : .none)
      .overlay(alignment: .bottom) {
        Capsule().fill(CalendarBlockStyle.color(block.kind).opacity(0.3)).frame(width: 24, height: 3)
          .padding(.vertical, 4).frame(maxWidth: .infinity).contentShape(Rectangle())
          .highPriorityGesture(drag(resizing: true))
      }
      .contextMenu { Button("Изменить блок", systemImage: "pencil", action: open) }
      .onChange(of: tracking) { _, value in if !value { cancelled() } }
  }
}
