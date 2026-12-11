import LockedInDomain
import SwiftUI

struct ProjectDraftRow: View {
  @Bindable var model: AppModel
  @Binding var draft: ProjectTaskDraft
  @Binding var planningTaskID: UUID?
  var readOnly = false
  var edit: () -> Void
  var remove: () -> Void
  @State private var showPlanning = false
  var body: some View {
    HStack(alignment: .top, spacing: 9) {
      Button { draft.completed.toggle() } label: {
        Image(systemName: draft.completed ? "checkmark.circle.fill" : "circle")
          .font(.system(size: 17)).foregroundStyle(draft.completed ? Color.accent : .secondary)
      }.buttonStyle(.plain).padding(.top, 2).disabled(readOnly)
      Button(action: edit) {
        VStack(alignment: .leading, spacing: 4) {
          Text(draft.input.title).font(.body.weight(.medium)).strikethrough(draft.completed)
            .foregroundStyle(draft.completed ? .secondary : .primary)
            .frame(maxWidth: .infinity, alignment: .leading)
          if let date = draft.input.plannedAt ?? draft.input.plannedDate.flatMap(DateOnly.parse) {
            Text(date.formatted(draft.input.plannedAt == nil ? .dateTime.day().month() : .dateTime.day().month().hour().minute())
              + (draft.input.durationMinutes.map { " · \($0) мин" } ?? ""))
              .font(.caption).foregroundStyle(.secondary)
          }
          if !draft.input.tagIDs.isEmpty {
            TaskTagStyle.label(model.snapshot.tags.filter { draft.input.tagIDs.contains($0.id) })
              .font(.caption).lineLimit(2)
          }
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      Picker("Список", selection: $draft.input.listID) {
        Text("Входящие").tag(UUID?.none)
        ForEach(model.snapshot.rootLists) { Text($0.name).tag(Optional($0.id)) }
      }.labelsHidden().frame(maxWidth: 150).disabled(readOnly)
      Button { showPlanning = true } label: {
        Image(systemName: !draft.input.hasPlanning ? "calendar.badge.plus" : "calendar")
          .frame(width: 26, height: 24).contentShape(Rectangle())
          .foregroundStyle(!draft.input.hasPlanning ? Color.secondary : Color.accent)
      }.buttonStyle(.plain).accessibilityLabel("Планирование задачи").disabled(readOnly)
        .popover(isPresented: $showPlanning) {
          ProjectDraftPlanning(input: $draft.input).disabled(readOnly)
        }
        .onChange(of: showPlanning) { _, shown in planningTaskID = shown ? draft.id : nil }
        .onChange(of: readOnly) { _, locked in if locked { showPlanning = false } }
    }
    .padding(12).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
    .contextMenu {
      Button(readOnly ? "Открыть задачу" : "Изменить задачу", systemImage: readOnly ? "eye" : "pencil", action: edit)
      if !readOnly {
        Button(draft.taskID == nil ? "Убрать задачу" : "Убрать из проекта", systemImage: "minus.circle", action: remove)
      }
    }
  }
}

private struct ProjectDraftPlanning: View {
  @Binding var input: TaskInput
  @Environment(\.dismiss) private var dismiss
  @State private var start = Date.now
  @State private var hasTime = false
  private var hasPlan: Binding<Bool> {
    Binding(get: { input.hasPlanning }, set: { enabled in
      if !enabled && hasTime { input.durationMinutes = nil }
      storePlanning(enabled: enabled)
      if enabled && hasTime && input.durationMinutes == nil { input.durationMinutes = 60 }
    })
  }
  private func storePlanning(enabled: Bool = true) {
    input.plannedAt = enabled && hasTime ? start : nil
    input.plannedDate = enabled && !hasTime ? DateOnly.string(start) : nil
    if !input.hasDate { input.reminderMode = ReminderMode.none }
    else if input.reminderMode == .alarm && input.plannedAt == nil && (input.plannedDate != nil || input.deadlineAt == nil) { input.reminderMode = .notification }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Toggle("В календаре", isOn: hasPlan).toggleStyle(.switch).controlSize(.small)
      if input.hasPlanning {
        DatePicker("Дата", selection: $start, displayedComponents: .date)
        Toggle("Время", isOn: Binding(get: { hasTime }, set: { enabled in
          if enabled && !hasTime && input.durationMinutes == nil { input.durationMinutes = 60 }
          if !enabled { input.durationMinutes = nil }
          hasTime = enabled
        })).toggleStyle(.switch).controlSize(.small)
        if hasTime {
        #if os(iOS)
        DatePicker("Время", selection: $start, displayedComponents: .hourAndMinute)
          .datePickerStyle(.wheel).labelsHidden().frame(height: 130).clipped()
        #else
        DatePicker("Время", selection: $start, displayedComponents: .hourAndMinute)
        #endif
        }
        if input.durationMinutes != nil {
        HStack {
          Text("Длительность")
          Spacer()
          TextField("Минут", value: Binding(get: { input.durationMinutes ?? 60 },
            set: { input.durationMinutes = $0 }), format: .number)
            .multilineTextAlignment(.trailing).textFieldStyle(.plain).frame(width: 60)
          Text("мин").foregroundStyle(.secondary)
        }
        }
      }
      HStack { Spacer(); Button("Готово") { dismiss() }.buttonStyle(.borderedProminent) }
    }.padding(18).frame(width: 290)
      .onAppear { start = input.plannedAt ?? input.plannedDate.flatMap(DateOnly.parse) ?? .now; hasTime = input.plannedAt != nil }
      .onChange(of: start) { _, _ in if input.hasPlanning { storePlanning() } }
      .onChange(of: hasTime) { _, _ in if input.hasPlanning { storePlanning() } }
      .dismissOnOutsideClick()
      .submitOnEnter { dismiss() }
  }
}
