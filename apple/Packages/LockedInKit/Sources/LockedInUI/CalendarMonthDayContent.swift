import LockedInDomain
import SwiftUI

struct CalendarMonthDayLabels: Equatable {
  var day: String
  var month: String
  var accessibility: String
  var monthStart: Date
  var isMonthStart: Bool

  init(_ date: Date) {
    day = date.formatted(.dateTime.day())
    month = date.formatted(.dateTime.month(.abbreviated))
    accessibility = date.formatted(date: .complete, time: .omitted)
    monthStart = Calendar.current.dateInterval(of: .month, for: date)!.start
    isMonthStart = Calendar.current.component(.day, from: date) == 1
  }
}

// The continuously changing row height belongs to the parent frame.
// This content only changes when data or the amount of visible detail changes.
struct CalendarMonthDayContent: View, Equatable {
  var labels: CalendarMonthDayLabels
  var current: Bool
  var today: Bool
  var inactiveDateOpacity: Double
  var items: [TaskRecord]
  var blocks: [CalendarBlockRecord]
  var tags: [TagRecord]
  var pendingIDs: Set<UUID>
  var titleLimit: Int?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 3) {
        Text(labels.day).font(.caption.weight(current ? .bold : .regular))
          .foregroundStyle(today ? Color.white : current ? Color.primary : Color.primary.opacity(inactiveDateOpacity))
          .frame(width: 24, height: 24)
          .background(today ? Color.accent : .clear, in: Circle())
        if labels.isMonthStart {
          Text(labels.month).font(.system(size: 9, weight: .medium))
            .foregroundStyle(Color.primary.opacity(current ? 0.8 : inactiveDateOpacity))
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        Spacer(minLength: 0)
        ForEach(blocks.prefix(2)) { block in
          Image(systemName: CalendarBlockStyle.symbol(block.kind)).font(.system(size: 9))
            .foregroundStyle(CalendarBlockStyle.color(block.kind).opacity(0.65)).help(block.title)
        }
      }
      let limit = titleLimit ?? 3
      let shown = min(items.count, limit)
      let rowHeight: CGFloat = titleLimit == nil ? 4 : 16
      let previewHeight = max(0, CGFloat(shown) * (rowHeight + 4) - 4)
      ZStack(alignment: .topLeading) {
        CalendarMonthTaskTitles(items: Array(items.prefix(6)), tags: tags, pendingIDs: pendingIDs)
          .equatable().opacity(titleLimit == nil ? 0 : 1)
          .accessibilityHidden(titleLimit == nil)
        CalendarMonthTaskBars(items: Array(items.prefix(3)), tags: tags)
          .equatable().opacity(titleLimit == nil ? 1 : 0)
          .accessibilityHidden(titleLimit != nil)
      }.frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: previewHeight, alignment: .topLeading).clipped()
      Text("+\(max(0, items.count - limit))").font(.system(size: 10)).foregroundStyle(.secondary)
        .frame(height: items.count > limit ? 12 : 0, alignment: .topLeading)
        .opacity(items.count > limit ? 1 : 0).clipped()
    }.padding(5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .foregroundStyle(.primary)
      .transaction { transaction in
        transaction.animation = nil
        transaction.disablesAnimations = true
      }
  }
}

// Both representations stay mounted at a fixed intrinsic height. Pinch changes
// only their visibility and the outer clipping rect, never the task text layout.
private struct CalendarMonthTaskTitles: View, Equatable {
  var items: [TaskRecord]
  var tags: [TagRecord]
  var pendingIDs: Set<UUID>

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(items) { task in
        let color = TaskTagStyle.color(task, tags: tags)
        Text(task.title).font(.system(size: 10, weight: .medium)).strikethrough(task.completed).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 3)
          .frame(height: 16).foregroundStyle(color)
          .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
          .overlay(alignment: .trailing) { PendingSyncBadge(pending: pendingIDs.contains(task.id)) }
      }
    }.fixedSize(horizontal: false, vertical: true)
      .frame(height: max(0, CGFloat(items.count) * 20 - 4), alignment: .topLeading)
  }
}

private struct CalendarMonthTaskBars: View, Equatable {
  var items: [TaskRecord]
  var tags: [TagRecord]

  var body: some View {
    VStack(spacing: 4) {
      ForEach(items) { task in
        Capsule().fill(TaskTagStyle.color(task, tags: tags))
          .frame(height: 4).opacity(task.completed ? 0.4 : 0.8)
      }
    }.fixedSize(horizontal: false, vertical: true)
      .frame(height: max(0, CGFloat(items.count) * 8 - 4), alignment: .topLeading)
  }
}
