import LockedInData
import LockedInDomain
import SwiftUI

struct CalendarBlockEditor: View {
  @Bindable var model: AppModel
  private let block: CalendarBlockRecord?
  private let kind: CalendarBlockKind
  private let timeZone: String
  @State private var draftID: UUID
  @State private var title: String
  @State private var startsAt: Date
  @State private var durationMinutes: Int
  @State private var repeats: Bool
  @State private var weekdays: Set<Int>
  @State private var saving = false
  @State private var message: String?
  @Environment(\.dismiss) private var dismiss
  @FocusState private var titleFocused: Bool

  init(model: AppModel, block: CalendarBlockRecord? = nil, preset: CalendarBlockKind = .custom, date: Date = .now) {
    self.model = model; self.block = block
    let kind = block?.kind ?? preset
    self.kind = kind
    let requestedZone = block?.timeZone ?? model.snapshot.user.timeZone
    let zone = TimeZone(identifier: requestedZone) ?? .current
    self.timeZone = zone.identifier
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
    let hour = kind == .sleep ? 23 : kind == .lunch ? 13 : calendar.component(.hour, from: .now)
    let minute = kind == .custom ? calendar.component(.minute, from: .now) / 15 * 15 : 0
    let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
    _draftID = State(initialValue: block?.id ?? UUID())
    _title = State(initialValue: block?.title ?? (kind == .custom ? "" : CalendarBlockStyle.title(kind)))
    _startsAt = State(initialValue: block?.startsAt ?? start)
    _durationMinutes = State(initialValue: block?.durationMinutes ?? (kind == .sleep ? 540 : 60))
    _repeats = State(initialValue: block?.weekdays.isEmpty == false)
    _weekdays = State(initialValue: Set(block?.weekdays ?? []))
  }
  private var calendar: Calendar {
    var value = Calendar(identifier: .gregorian)
    value.timeZone = TimeZone(identifier: timeZone) ?? .current
    return value
  }
  private var end: Date { startsAt.addingTimeInterval(Double(durationMinutes) * 60) }
  private var canSave: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving && (1...1440).contains(durationMinutes) }
  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          HStack(spacing: 12) {
            Image(systemName: CalendarBlockStyle.symbol(kind)).font(.title2)
              .foregroundStyle(CalendarBlockStyle.color(kind)).frame(width: 30)
            TextField("Название блока", text: $title).textFieldStyle(.plain)
              .font(.system(size: 21, weight: .semibold, design: .rounded)).focused($titleFocused)
              .submitLabel(.done).onSubmit { Task { await save() } }
          }.padding(14).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
          VStack(spacing: 12) {
            DatePicker("Дата", selection: $startsAt, displayedComponents: .date).datePickerStyle(.compact)
            #if os(iOS)
            DatePicker("Начало", selection: $startsAt, displayedComponents: .hourAndMinute)
              .datePickerStyle(.wheel).labelsHidden().frame(height: 130).clipped()
              .accessibilityLabel("Начало блока")
            #else
            DatePicker("Начало", selection: $startsAt, displayedComponents: .hourAndMinute).datePickerStyle(.compact)
            #endif
            HStack {
              Text("Длительность")
              Spacer()
              TextField("Минут", value: $durationMinutes, format: .number).textFieldStyle(.plain)
                .multilineTextAlignment(.trailing).frame(width: 54).onSubmit { Task { await save() } }
              Text("мин").foregroundStyle(.secondary)
              Stepper("Длительность", value: $durationMinutes, in: 1...1440, step: 15).labelsHidden()
            }
            HStack {
              Text("До").foregroundStyle(.secondary)
              Spacer()
              Text(end.formatted(calendar.isDate(startsAt, inSameDayAs: end) ? .dateTime.hour().minute() : .dateTime.day().month().hour().minute()))
                .foregroundStyle(.secondary).monospacedDigit()
            }.font(.caption)
          }.padding(14).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
          VStack(alignment: .leading, spacing: 12) {
            Toggle("Повторять", isOn: $repeats).toggleStyle(.switch).controlSize(.small)
            if repeats {
              HStack(spacing: 5) {
                ForEach(1...7, id: \.self) { day in
                  let selected = weekdays.contains(day)
                  Button {
                    if selected { if weekdays.count > 1 { weekdays.remove(day) } }
                    else { weekdays.insert(day) }
                  } label: {
                    Text(["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"][day - 1])
                      .font(.caption.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 7)
                      .foregroundStyle(selected ? Color.accent : .secondary)
                      .background(selected ? Color.accent.opacity(0.15) : Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7))
                  }.buttonStyle(.plain)
                }
              }
              Text("Изменения применяются ко всем повторениям.").font(.caption).foregroundStyle(.secondary)
            }
          }.padding(14).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
          if block != nil {
            Button("Удалить блок", role: .destructive) { Task { await remove() } }.buttonStyle(.plain).font(.subheadline)
              .disabled(saving).padding(.horizontal, 4)
          }
          EditorFooter(message: message)
        }.padding(16)
      }
      Divider().opacity(0.5)
      HStack {
        Button("Закрыть", action: finishOutside).buttonStyle(.plain).foregroundStyle(.secondary)
          .keyboardShortcut(.cancelAction).disabled(saving)
        Spacer()
        Button("Готово") { Task { await save() } }.buttonStyle(.borderedProminent)
          .keyboardShortcut(.return, modifiers: .command).disabled(!canSave)
      }.padding(14)
    }.modifier(TaskInspectorGlass())
      .environment(\.timeZone, TimeZone(identifier: timeZone) ?? .current)
      .onAppear { titleFocused = block == nil && kind == .custom }
      .onChange(of: repeats) { _, value in if value && weekdays.isEmpty { weekdays = Set(1...7) } }
      .dismissOnOutsideClick(enabled: !saving, perform: finishOutside)
      .submitOnEnter(enabled: !saving) { Task { await save() } }
      .interactiveDismissDisabled(saving)
      #if os(macOS)
      .background { MacTaskBackgroundScrollLock().allowsHitTesting(false) }
      .frame(width: 380, height: 440)
      #else
      .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
      .background { TaskSwipeDismiss(enabled: !saving, attempt: finishOutside).allowsHitTesting(false) }
      #endif
  }
  private func finishOutside() {
    guard !saving else { return }
    dismiss()
  }
  private func save() async {
    guard canSave else { return }
    saving = true
    defer { saving = false }
    do {
      var input = CalendarBlockInput(title: title.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind,
        startsAt: startsAt, durationMinutes: durationMinutes, weekdays: repeats ? weekdays.sorted() : [], timeZone: timeZone)
      input.id = block?.id ?? draftID
      if let block, CalendarBlockInput(block) == input { dismiss(); return }
      try CalendarBlocks.validate(input)
      try await model.mutate(.calendarBlock(block?.id, input))
      dismiss()
    } catch { message = UserFacingErrors.message(error) }
  }
  private func remove() async {
    guard !saving, let block else { return }
    saving = true
    defer { saving = false }
    do { try await model.mutate(.deleteCalendarBlock(block.id)); dismiss() }
    catch { message = UserFacingErrors.message(error) }
  }
}
