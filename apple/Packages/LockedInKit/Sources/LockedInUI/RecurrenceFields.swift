import LockedInDomain
import SwiftUI

struct RecurrenceFields: View {
  @Binding var rule: RecurrenceRule?
  let startDate: String?
  let timeZone: String
  @State private var expanded = false
  private var enabled: Binding<Bool> {
    Binding(get: { rule != nil }, set: { value in
      if value, let startDate {
        rule = RecurrenceRule(startDate: startDate, timeZone: timeZone); expanded = true
      } else { rule = nil; expanded = false }
    })
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Image(systemName: "repeat").font(.title3).foregroundStyle(.secondary).frame(width: 24)
        Button { if rule != nil { expanded.toggle() } } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text("Повтор").foregroundStyle(.primary)
            if let rule { Text(rule.summary).font(.caption).foregroundStyle(.secondary) }
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
        Toggle("Повтор", isOn: enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
          .disabled(startDate == nil && rule == nil)
      }
      if startDate == nil && rule == nil {
        Text("Сначала укажи дату планирования.").font(.caption).foregroundStyle(.secondary)
      }
      if expanded, let current = rule {
        Divider()
        Picker("Отсчёт", selection: binding(\.mode, fallback: .schedule)) {
          ForEach(RecurrenceMode.allCases) { Text($0.title).tag($0) }
        }
        HStack {
          Picker("Каждые", selection: binding(\.frequency, fallback: .day)) {
            ForEach(RecurrenceFrequency.allCases) { Text($0.title).tag($0) }
          }
          Stepper(value: binding(\.interval, fallback: 1), in: 1...99) { Text("\(current.interval)").monospacedDigit() }.fixedSize()
        }
        if current.frequency == .week && current.mode == .schedule {
          HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { day in
              let selected = current.weekdays?.contains(day) == true
              Button {
                var days = Set(rule?.weekdays ?? [])
                if selected { if days.count > 1 { days.remove(day) } } else { days.insert(day) }
                rule?.weekdays = days.sorted()
              } label: {
                Text(["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"][day - 1])
                  .font(.caption.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 6)
                  .background(selected ? Color.accent.opacity(0.18) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                  .foregroundStyle(selected ? Color.accent : .secondary)
              }.buttonStyle(.plain)
            }
          }
        }
        Picker("Окончание", selection: Binding(get: { current.endDate != nil ? 1 : current.count != nil ? 2 : 0 }, set: { value in
          rule?.endDate = value == 1 ? current.day(current.calendar.date(byAdding: .month, value: 1, to: current.date(startDate ?? current.startDate))!) : nil
          rule?.count = value == 2 ? 10 : nil
        })) {
          Text("Никогда").tag(0); Text("До даты").tag(1); Text("После N повторений").tag(2)
        }
        if let end = current.endDate {
          DatePicker("До", selection: Binding(get: { current.date(end) }, set: { rule?.endDate = current.day($0) }),
            in: current.date(startDate ?? current.startDate)..., displayedComponents: .date).datePickerStyle(.compact)
            .environment(\.timeZone, TimeZone(identifier: current.timeZone) ?? .current)
        }
        if let count = current.count {
          Stepper(value: Binding(get: { count }, set: { rule?.count = $0 }), in: 1...10000) { Text("Повторений: \(count)") }
        }
      }
    }.padding(12)
      .onChange(of: rule?.frequency) { _, _ in ensureWeekdays() }
      .onChange(of: rule?.mode) { _, _ in ensureWeekdays() }
  }
  private func binding<Value>(_ key: WritableKeyPath<RecurrenceRule, Value>, fallback: Value) -> Binding<Value> {
    Binding(get: { rule?[keyPath: key] ?? fallback }, set: { rule?[keyPath: key] = $0 })
  }
  private func ensureWeekdays() {
    guard let current = rule, current.frequency == .week, current.mode == .schedule, current.weekdays?.isEmpty != false else { return }
    rule?.weekdays = [(current.calendar.component(.weekday, from: current.date(current.startDate)) + 5) % 7 + 1]
  }
}
