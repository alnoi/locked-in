import LockedInDomain
import SwiftUI

struct CalendarAllDayTaskCard: View {
  @Bindable var model: AppModel
  let task: TaskRecord
  var open: () -> Void
  var dragEnded: @MainActor @Sendable () -> Void = {}
  private var color: Color { TaskTagStyle.color(task, tags: model.snapshot.tags) }
  var body: some View {
    Group {
      if task.completed { card }
      else {
        card.onDrag { ListDragProvider(text: task.id.uuidString) { Task { @MainActor in dragEnded() } } }
      }
    }.contextMenu {
      Button("Открыть", action: open)
      Button(task.completed ? "Вернуть в работу" : "Завершить") { model.perform(.completed(task.id, !task.completed)) }.disabled(!model.canEdit)
      if !task.completed {
        if task.recurrence != nil {
          Button("Пропустить повторение", systemImage: "forward.end") { model.perform(.recurrenceAction(task.id, "skip")) }.disabled(!model.canEdit)
        }
        Button("Убрать из календаря") { model.perform(.task(task.id, CalendarTaskNavigation.unschedule(task))) }.disabled(!model.canEdit)
      }
    }
  }
  private var card: some View {
    Button(action: open) {
      HStack(spacing: 4) {
        Text(task.title).font(.caption.weight(.medium)).strikethrough(task.completed)
          .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        PendingSyncBadge(pending: model.visibleUnsyncedTaskIDs.contains(task.id))
      }.padding(.horizontal, 7).frame(height: 26).foregroundStyle(color)
        .background(color.opacity(task.completed ? 0.06 : 0.13), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(RoundedRectangle(cornerRadius: 6))
    }.buttonStyle(.plain)
  }
}
