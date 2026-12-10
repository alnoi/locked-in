import LockedInDomain
import SwiftUI

struct CalendarBlockChoice: Identifiable {
  let id = UUID()
  let preset: CalendarBlockKind
}

struct CalendarBlockMenu: View {
  @Bindable var model: AppModel
  let date: Date
  @State private var choice: CalendarBlockChoice?
  var body: some View {
    Menu {
      ForEach([CalendarBlockKind.sleep, .lunch, .custom], id: \.self) { kind in
        Button { choice = CalendarBlockChoice(preset: kind) } label: {
          Label(CalendarBlockStyle.title(kind), systemImage: CalendarBlockStyle.symbol(kind))
        }
      }
    } label: {
      Label("Добавить блок", systemImage: "rectangle.badge.plus")
    }.disabled(!model.canEdit)
      .sheet(item: $choice) { selection in
        CalendarBlockEditor(model: model, preset: selection.preset, date: date)
      }
  }
}

enum CalendarBlockStyle {
  static func title(_ kind: CalendarBlockKind) -> String {
    switch kind { case .sleep: "Сон"; case .lunch: "Обед"; case .custom: "Свой блок" }
  }
  static func symbol(_ kind: CalendarBlockKind) -> String {
    switch kind { case .sleep: "moon.fill"; case .lunch: "fork.knife"; case .custom: "rectangle" }
  }
  static func color(_ kind: CalendarBlockKind) -> Color {
    switch kind { case .sleep: .indigo; case .lunch: .orange; case .custom: .accent }
  }
  static func monthRecords(blocks: [CalendarBlockRecord], on date: Date, calendar: Calendar) -> [CalendarBlockRecord] {
    var seen = Set<UUID>()
    return CalendarBlocks.occurrences(in: blocks, on: date, calendar: calendar).compactMap { occurrence in
      seen.insert(occurrence.block.id).inserted ? occurrence.block : nil
    }
  }
}
