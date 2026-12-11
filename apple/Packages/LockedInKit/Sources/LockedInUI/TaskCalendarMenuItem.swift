import LockedInDomain
import SwiftUI

struct TaskCalendarMenuItem: View {
  @Bindable var model: AppModel
  let task: TaskRecord
  var replan: () -> Void
  var body: some View {
    if task.completed {
      if task.hasPlanning {
        Button("Перейти в календарь", systemImage: "calendar") { model.openCalendar(task.id) }
      }
    } else if WidgetAgenda.needsRescheduling(task) {
      Button("Запланировать заново", systemImage: "calendar.badge.clock", action: replan)
        .disabled(!model.canEdit)
    } else {
      Button(!task.hasPlanning ? "Запланировать" : "Перейти в календарь",
        systemImage: !task.hasPlanning ? "calendar.badge.plus" : "calendar") {
        model.openCalendar(task.id)
      }.disabled(!task.hasPlanning && !model.canEdit)
    }
  }
}
