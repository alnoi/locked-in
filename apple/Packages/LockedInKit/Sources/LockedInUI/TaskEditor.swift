import LockedInData
import LockedInDomain
import SwiftUI

struct TaskEditor: View {
  @Bindable var model: AppModel
  let presentation: TaskPresentation
  private let close: (() -> Void)?
  private let saveOnOutside: Bool
  private let inheritedTagsOverride: [UUID]?
  private let projectDeadlineOverride: TaskInput?
  private let originalRecurrence: TaskRecurrence?
  private let draftSave: ((TaskInput) throws -> Void)?
  private let readOnlyOverride: Bool
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dismiss) private var presentationDismiss
  @Environment(\.openURL) private var openURL
  @State private var reminderMode: ReminderMode
  @State private var reminderMinutesBefore: Int
  @State private var reminderHint: String?
  @State private var requestingPermission = false
  @State private var showPermissionSettings = false
  @State private var links: TaskLinks
  @State private var urlDraft = ""
  @State private var urlFocusRequest = 0
  @State private var noteSaving = false
  @State private var attachmentSaving = false
  @State private var attachmentDirty = false
  @State private var attachmentBaseline: Set<UUID> = []
  @State private var savedInput: TaskInput
  @State private var input: TaskInput
  @State private var hasDeadline: Bool
  @State private var hasDeadlineTime: Bool
  @State private var showDeadlineTime = false
  @State private var deadline: Date
  @State private var hasPlan: Bool
  @State private var hasPlanTime: Bool
  @State private var showPlanningTime = false
  @State private var planned: Date
  @State private var hasDuration: Bool
  @State private var duration: Int
  @State private var errorMessage: String?
  @State private var confirmDelete = false
  @State private var recurrenceRule: RecurrenceRule?
  @State private var recurrenceScope: String?
  @State private var recurrenceEditID = UUID()
  @State private var showRecurrenceScope = false
  @State private var recurrenceSaveOnlyIfChanged = false
  @State private var saving = false
  @State private var comment = ""
  @State private var commentImages: [NoteImage] = []
  @State private var editingCommentID: UUID?
  @FocusState private var titleFocused: Bool
  init(model: AppModel, presentation: TaskPresentation, saveOnOutside: Bool = false, close: (() -> Void)? = nil, draftSave: ((TaskInput) throws -> Void)? = nil, inheritedTagIDs: [UUID]? = nil, projectDeadline: TaskInput? = nil, readOnly: Bool = false) {
    originalRecurrence = presentation.taskID.flatMap { id in model.snapshot.tasks.first { $0.id == id }?.recurrence }
    _recurrenceRule = State(initialValue: presentation.taskID.flatMap { id in model.snapshot.tasks.first { $0.id == id }?.recurrence?.rule })
    self.model = model
    self.presentation = presentation
    self.close = close
    self.saveOnOutside = saveOnOutside
    self.draftSave = draftSave
    self.readOnlyOverride = readOnly
    self.inheritedTagsOverride = inheritedTagIDs
    self.projectDeadlineOverride = projectDeadline
    _reminderMinutesBefore = State(initialValue: presentation.input.reminderMinutesBefore ?? 0)
    var initial = TaskTagInheritance.resolving(presentation.input, id: presentation.taskID, in: model.snapshot)
    if let inheritedTagIDs {
      initial = TaskTagInheritance.applying(initial, own: initial.ownTagIDs ?? [], inherited: inheritedTagIDs)
    }
    if let projectDeadline {
      initial = TaskDeadlineInheritance.constraining(initial, to: projectDeadline, timeZone: model.snapshot.user.timeZone)
    } else {
      initial = TaskDeadlineInheritance.resolving(initial, in: model.snapshot)
    }
    _reminderMode = State(initialValue: initial.reminderMode ?? .none)
    _input = State(initialValue: initial)
    _savedInput = State(initialValue: initial)
    _links = State(initialValue: TaskLinks(stored: presentation.input.description))
    _hasDeadline = State(
      initialValue: initial.deadlineAt != nil || initial.deadlineDate != nil)
    _hasDeadlineTime = State(initialValue: initial.deadlineAt != nil)
    _deadline = State(
      initialValue: initial.deadlineAt ?? initial.deadlineDate.flatMap(
        DateOnly.parse) ?? .now)
    _hasPlan = State(initialValue: presentation.input.hasPlanning)
    _hasPlanTime = State(initialValue: presentation.input.plannedAt != nil)
    _planned = State(initialValue: presentation.input.plannedAt ?? presentation.input.plannedDate.flatMap(DateOnly.parse) ?? .now)
    _hasDuration = State(initialValue: presentation.input.durationMinutes != nil)
    _duration = State(initialValue: presentation.input.durationMinutes ?? 60)
  }
  var body: some View {
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let id = presentation.taskID, model.visibleUnsyncedTaskIDs.contains(id) {
            Label("Сохранено на устройстве · ожидает синхронизации", systemImage: "flag.fill")
              .font(.caption).foregroundStyle(.red).padding(.horizontal, 12)
          }
          inspectorGroup {
            TextField("Название задачи", text: $input.title, axis: .vertical)
              .font(.system(size: 23, weight: .semibold, design: .rounded)).lineLimit(1...4)
              .textFieldStyle(.plain).focused($titleFocused).accessibilityIdentifier("task-title")
              .submitLabel(.done).onSubmit { Task { await save() } }
              .padding(14).disabled(isReadOnly)
          }
          if let taskID = presentation.taskID { comments(taskID) }
          inspectorSection("Организация") {
            inspectorRow("Список", symbol: "list.bullet") {
              Picker("Список", selection: $input.listID) {
                Text("Входящие").tag(UUID?.none)
                ForEach(model.snapshot.rootLists) { Text($0.name).tag(Optional($0.id)) }
              }.labelsHidden().fixedSize()
            }
            groupDivider
            inspectorRow("Теги", symbol: "number") {
              Menu {
                if model.snapshot.tags.isEmpty { Text("Пока нет тегов") }
                ForEach(model.snapshot.tags) { tag in
                  Toggle(
                    tag.name,
                    isOn: Binding(
                      get: { input.tagIDs.contains(tag.id) },
                      set: { selected in
                        input = TaskTagInheritance.setting(tag.id, selected: selected, input: input, inherited: inheritedTags)
                      })).disabled(inheritedTags.contains(tag.id))
                    .help(inheritedTags.contains(tag.id) ? "Тег проекта" : tag.name)
                }
              } label: {
                Text(input.tagIDs.isEmpty ? "Выбрать" : "Выбрано: \(input.tagIDs.count)")
                  .foregroundStyle(.secondary)
              }
              .menuStyle(.borderlessButton).fixedSize()
              .boundedTaskSelectionMenu(.tags, titles: model.snapshot.tags.map(\.name))
            }
            if !input.tagIDs.isEmpty {
              Text(
                model.snapshot.tags.filter { input.tagIDs.contains($0.id) }.map { "#" + $0.name }
                  .joined(separator: "  ")
              )
              .font(.caption).foregroundStyle(Color.accent).padding(.horizontal, 14).padding(
                .bottom, 12)
            }
            if draftSave == nil && !hasChildren && input.isProject != true {
              groupDivider
              inspectorRow("Проект", symbol: "square.stack") {
                Picker("Проект", selection: $input.parentID) {
                  Text("Без проекта").tag(UUID?.none)
                  ForEach(projectChoices) { project in
                    Text(project.title).tag(Optional(project.id)).disabled(project.completed)
                  }
                }.labelsHidden().frame(maxWidth: 175, alignment: .trailing)
                  .boundedTaskSelectionMenu(.projects, titles: ["Без проекта"] + projectChoices.map(\.title))
              }
            }
          }.disabled(isReadOnly)
          inspectorSection("Планирование") {
            inspectorRow("В календаре", symbol: "calendar.badge.clock") {
              Toggle("В календаре", isOn: $hasPlan).labelsHidden().toggleStyle(.switch).controlSize(
                .small)
            }
            if hasPlan { planningFields.padding(.horizontal, 14).padding(.bottom, 12) }
            groupDivider
            inspectorRow("Длительность", symbol: "hourglass") {
              if hasDuration {
                TextField("Минут", value: $duration, format: .number).textFieldStyle(.plain)
                  .onSubmit { Task { await save() } }
                  .multilineTextAlignment(.trailing).frame(width: 45)
                Text("мин").foregroundStyle(.secondary)
              }
              Toggle("Длительность", isOn: $hasDuration).labelsHidden().toggleStyle(.switch)
                .controlSize(.small)
            }
          }.disabled(isReadOnly)
          inspectorSection("Дедлайн") {
            inspectorRow("Дедлайн", symbol: "calendar") {
              Toggle("Дедлайн", isOn: $hasDeadline).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            if hasDeadline { deadlineFields.padding(.horizontal, 14).padding(.bottom, 10) }
            projectDeadlineHint
            groupDivider
            inspectorRow("Напоминание", symbol: reminderMode.symbol) { reminderControls }
            reminderFeedback.padding(.horizontal, 14)
          }.disabled(isReadOnly)
          if draftSave == nil && input.isProject != true {
            inspectorSection("Повторение") {
              RecurrenceFields(rule: $recurrenceRule, startDate: recurrenceStartDate,
                timeZone: model.snapshot.user.timeZone)
                .disabled(isReadOnly)
            }
          }
          inspectorSection("Ссылки") {
            if isReadOnly { TaskReadOnlyLinks(links: links) }
            else { TaskLinksField(links: $links, draft: $urlDraft, focusRequest: urlFocusRequest, onSave: persistLinks, onSubmit: { Task { await save() } }) }
          }.id("task-links")
          if isCompleted {
            Button("Вернуть в работу") { Task { await taskAction(.complete) } }
              .buttonStyle(.plain).font(.subheadline).padding(.horizontal, 12)
              .disabled(!model.canEdit || saving || noteSaving || attachmentSaving)
          }
          if presentation.taskID != nil && (!readOnlyOverride || isCompleted) {
            Button("Удалить задачу", role: .destructive) { confirmDelete = true }
              .buttonStyle(.plain).font(.subheadline).padding(.horizontal, 12)
          }
          EditorFooter(message: errorMessage)
        }.padding(12)
      }.onChange(of: urlFocusRequest) { _, _ in
        withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo("task-links", anchor: .center) }
      }
      }
      Divider().opacity(0.5)
      HStack {
        Button(isReadOnly ? "Закрыть" : "Отмена") { dismissEditor() }.buttonStyle(.plain).foregroundStyle(.secondary)
          .disabled(
            model.isMutating)
        Spacer()
        if !isReadOnly {
          Button(isCreating ? "Создать" : "Сохранить") { Task { await save() } }
            .buttonStyle(.borderedProminent).controlSize(.small)
            .disabled(
              !model.canEdit || requestingPermission || saving || noteSaving || attachmentSaving || deadlineExceedsProject
                || input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .keyboardShortcut(.return, modifiers: .command)
        }
      }.padding(14)
    }
    .modifier(TaskInspectorGlass())
    .onChange(of: model.undoRevision) { _, _ in reloadAfterUndo() }
    .onChange(of: isReadOnly) { _, readOnly in
      if readOnly {
        reloadAfterUndo(force: true)
        comment = ""; commentImages = []; editingCommentID = nil
        showDeadlineTime = false; showPlanningTime = false; showRecurrenceScope = false
      }
    }
    .onChange(of: hasDeadline) { _, enabled in if !enabled { hasDeadlineTime = false } }
    .onChange(of: hasPlan) { _, enabled in if !enabled && hasPlanTime { removePlanningTime() } }
    .onChange(of: recurrenceStartDate) { _, date in if date == nil { recurrenceRule = nil; if !hasDeadline { reminderMode = .none } } }
    .onChange(of: hasPreciseReminderTime) { _, precise in if !precise && reminderMode == .alarm { reminderMode = .notification } }
    .confirmationDialog("Удалить задачу?", isPresented: $confirmDelete, titleVisibility: .visible) {
      if originalRecurrence != nil {
        Button("Только это повторение", role: .destructive) { Task { await deleteOccurrence(future: false) } }
        Button("Это и следующие", role: .destructive) { Task { await deleteOccurrence(future: true) } }
      } else {
      Button("Удалить", role: .destructive) {
        guard let id = presentation.taskID else { return }
        Task {
          do {
            try await model.mutate(.deleteTask(id))
            dismissEditor()
          } catch { errorMessage = UserFacingErrors.message(error) }
        }
      }
      }
    }
    .confirmationDialog("Изменить повторяющуюся задачу", isPresented: $showRecurrenceScope, titleVisibility: .visible) {
      if recurrenceRule == originalRecurrence?.rule {
        Button("Только это повторение") { recurrenceScope = "occurrence"; Task { await save(onlyIfChanged: recurrenceSaveOnlyIfChanged) } }
      }
      Button("Это и следующие") { recurrenceScope = "future"; Task { await save(onlyIfChanged: recurrenceSaveOnlyIfChanged) } }
      Button("Отмена", role: .cancel) {}
    }
    .onAppear { titleFocused = isCreating }
    .onChange(of: inheritedTags) { _, tags in
      guard !isReadOnly else { return }
      input = TaskTagInheritance.applying(input, own: input.ownTagIDs ?? [], inherited: tags)
    }
    #if os(macOS)
      .background { MacTaskBackgroundScrollLock().allowsHitTesting(false) }
      .frame(width: 380, height: 620)
    #else
      .presentationDetents([.large]).presentationDragIndicator(.visible)
      .background {
        TaskSwipeDismiss(enabled: !saving && !noteSaving && !attachmentSaving && !requestingPermission && !confirmDelete && !showRecurrenceScope,
          attempt: finishOutside).allowsHitTesting(false)
      }
    #endif
    .background {
      AppShortcutHandler(priority: 100, enabled: !confirmDelete && !showRecurrenceScope && !requestingPermission && !saving && !noteSaving && !attachmentSaving,
        focusOnAppear: !isCreating, submitDatePickerOnReturn: true, submitOnReturn: true, handle: handleShortcut).allowsHitTesting(false)
    }
    .dismissOnOutsideClick(enabled: close == nil && !saving && !noteSaving && !attachmentSaving && !requestingPermission && !confirmDelete && !showRecurrenceScope,
      perform: finishOutside)
    .interactiveDismissDisabled(saving || noteSaving || attachmentSaving || requestingPermission || showRecurrenceScope)
  }
  private func finishOutside() {
    guard !saving, !noteSaving, !attachmentSaving, !NoteAttachmentInteraction.isActive, !requestingPermission, !confirmDelete else { return }
    if isReadOnly { dismissEditor() }
    else if isCreating { finishCreation() }
    else { Task { await save(onlyIfChanged: true) } }
  }
  private func finishCreation() {
    guard isCreating, !saving, !requestingPermission else { return }
    if input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      dismissEditor()
    } else {
      Task { await save() }
    }
  }
  private func dismissEditor() {
    if let close { close() } else { presentationDismiss() }
  }
  private var isCreating: Bool { presentation.taskID == nil && draftSave == nil }
  private var currentTask: TaskRecord? {
    presentation.taskID.flatMap { id in model.snapshot.tasks.first { $0.id == id } }
  }
  private var isCompleted: Bool { currentTask?.completed == true }
  private var isReadOnly: Bool { readOnlyOverride || isCompleted }
  private var groupDivider: some View {
    Divider().padding(.leading, 46).padding(.trailing, 14).opacity(0.6)
  }
  private func inspectorGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 0, content: content)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.primary.opacity(colorScheme == .light ? 0.025 : 0.045), in: RoundedRectangle(cornerRadius: 14))
  }
  private func inspectorSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(
        .horizontal, 12)
      inspectorGroup(content: content)
    }
  }
  private func inspectorRow<Content: View>(
    _ title: String, symbol: String, @ViewBuilder content: () -> Content
  ) -> some View {
    HStack(spacing: 10) {
      Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(.secondary).frame(width: 22)
      Text(title)
      Spacer(minLength: 4)
      content()
    }.font(.body).padding(.horizontal, 14).padding(.vertical, 11)
  }
  private var reminderFeedback: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let reminderHint { Text(reminderHint).font(.caption).foregroundStyle(.secondary) }
      if showPermissionSettings {
        Button("Открыть настройки уведомлений") {
          openURL(TaskAlertScheduler.permissionSettingsURL)
        }
        .font(.caption).buttonStyle(.borderless)
      }
    }
  }
  private var reminderControls: some View {
    HStack(spacing: 10) {
      Button(reminderMode.title) {
        reminderHint = nil
        let next = reminderMode.next
        if next != .none && !hasPlan && !hasDeadline {
          reminderHint = "Сначала выбери дату планирования или дедлайна."
          return
        }
        if next == .alarm && !hasPreciseReminderTime {
          reminderMode = .none
          reminderHint = "Будильник требует точного времени. Сейчас напоминание выключено."
          return
        }
        if next == .alarm && !TaskAlertScheduler.supportsSystemAlarm {
          reminderMode = .none
          reminderHint = "Будильник доступен с iOS 26. Сейчас напоминание выключено."
          return
        }
        reminderMode = next
        showPermissionSettings = false
        if next != .none {
          requestingPermission = true
          Task {
            defer { requestingPermission = false }
            do { try await model.alertScheduler.prepare(next) } catch {
              reminderHint = model.friendly(error)
              showPermissionSettings = await model.alertScheduler.permissionDenied(for: next)
            }
          }
        }
        #if os(macOS)
          if next == .alarm {
            reminderHint =
              "На Mac будильник звучит при открытом приложении; при закрытом придёт уведомление."
          }
        #endif
      }.disabled(requestingPermission).accessibilityLabel(
        "Напоминание: " + reminderMode.title + ". Нажми, чтобы сменить режим")
      if reminderMode != .none {
        Menu {
          ForEach(TaskReminder.offsets, id: \.self) { minutes in
            Button(TaskReminder.offsetTitle(minutes)) { reminderMinutesBefore = minutes }
          }
        } label: {
          Text(TaskReminder.offsetTitle(reminderMinutesBefore)).lineLimit(1)
        }
      }
    }.font(.caption)
  }
  private var deadlineFields: some View {
    HStack(spacing: 8) {
      DeadlineDatePicker("Дата дедлайна", selection: $deadline, latest: deadlineUpperBound, displayedComponents: [.date])
        .datePickerStyle(.compact).labelsHidden().fixedSize()
      Spacer(minLength: 0)
      #if os(iOS)
      Button {
        hasDeadlineTime = true
        showDeadlineTime = true
      } label: {
        Text(hasDeadlineTime ? deadline.formatted(date: .omitted, time: .shortened) : "Добавить время")
          .font(.caption)
      }.popover(isPresented: $showDeadlineTime) {
        VStack(spacing: 12) {
          DeadlineDatePicker("Время дедлайна", selection: $deadline, latest: deadlineUpperBound, displayedComponents: [.hourAndMinute])
            .datePickerStyle(.wheel).labelsHidden().frame(height: 150).clipped()
            .accessibilityLabel("Время дедлайна")
          HStack {
            Button("Без времени") { hasDeadlineTime = false; showDeadlineTime = false }
            Spacer()
            Button("Готово") { showDeadlineTime = false }
          }
        }.padding().frame(width: 280).presentationCompactAdaptation(.popover)
      }
      #else
      if hasDeadlineTime {
        DeadlineDatePicker("Время дедлайна", selection: $deadline, latest: deadlineUpperBound, displayedComponents: [.hourAndMinute])
          .datePickerStyle(.compact).labelsHidden().fixedSize()
        Button { hasDeadlineTime = false } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).help("Убрать время дедлайна").accessibilityLabel("Убрать время дедлайна")
      } else {
        Button("Добавить время") { hasDeadlineTime = true }.buttonStyle(.plain)
          .font(.caption).foregroundStyle(Color.accent)
      }
      #endif
    }
  }
  private var planningFields: some View {
    HStack(spacing: 8) {
      DatePicker("Дата планирования", selection: $planned, displayedComponents: [.date])
        .datePickerStyle(.compact).labelsHidden().fixedSize()
      Spacer(minLength: 0)
      #if os(iOS)
      Button {
        addPlanningTime()
        showPlanningTime = true
      } label: {
        Text(hasPlanTime ? planned.formatted(date: .omitted, time: .shortened) : "Добавить время")
          .font(.caption)
      }.popover(isPresented: $showPlanningTime) {
        VStack(spacing: 12) {
          DatePicker("Время планирования", selection: $planned, displayedComponents: [.hourAndMinute])
            .datePickerStyle(.wheel).labelsHidden().frame(height: 150).clipped()
            .accessibilityLabel("Время планирования")
          HStack {
            Button("Без времени") { removePlanningTime(); showPlanningTime = false }
            Spacer()
            Button("Готово") { showPlanningTime = false }
          }
        }.padding().frame(width: 280).presentationCompactAdaptation(.popover)
      }
      #else
      if hasPlanTime {
        DatePicker("Время планирования", selection: $planned, displayedComponents: [.hourAndMinute])
          .datePickerStyle(.compact).labelsHidden().fixedSize()
        Button { removePlanningTime() } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).help("Убрать время планирования").accessibilityLabel("Убрать время планирования")
      } else {
        Button("Добавить время") { addPlanningTime() }.buttonStyle(.plain)
          .font(.caption).foregroundStyle(Color.accent)
      }
      #endif
    }
  }
  private func addPlanningTime() {
    if !hasPlanTime && !hasDuration {
      duration = 60
      hasDuration = true
    }
    hasPlanTime = true
  }
  private func removePlanningTime() {
    hasPlanTime = false
    hasDuration = false
  }
  private var hasPreciseReminderTime: Bool { hasPlan ? hasPlanTime : hasDeadline && hasDeadlineTime }
  private var recurrenceStartDate: String? {
    let rule = RecurrenceRule(startDate: "", timeZone: model.snapshot.user.timeZone)
    if hasPlan { return hasPlanTime ? rule.day(planned) : DateOnly.string(planned) }
    return nil
  }
  private var deadlineProject: TaskInput? {
    projectDeadlineOverride ?? input.parentID.flatMap { id in
      model.snapshot.tasks.first { $0.id == id }.map(TaskInput.init)
    }
  }
  private var deadlineUpperBound: Date {
    deadlineProject.flatMap {
      TaskDeadlineInheritance.latestAllowedInstant(for: $0, timeZone: model.snapshot.user.timeZone)
    } ?? .distantFuture
  }
  private var deadlineExceedsProject: Bool {
    guard hasDeadline, let project = deadlineProject else { return false }
    let proposed = TaskInput(deadlineDate: hasDeadlineTime ? nil : DateOnly.string(deadline),
      deadlineAt: hasDeadlineTime ? deadline : nil)
    let constrained = TaskDeadlineInheritance.constraining(proposed, to: project, timeZone: model.snapshot.user.timeZone)
    return proposed.deadlineDate != constrained.deadlineDate || proposed.deadlineAt != constrained.deadlineAt
  }
  private var deadlineLimitMessage: String {
    if !hasDeadlineTime && deadlineProject?.deadlineAt != nil {
      return "Укажи время или выбери более ранний день: дедлайн задачи не может быть позже дедлайна проекта."
    }
    return "Дедлайн задачи не может быть позже дедлайна проекта."
  }
  @ViewBuilder private var projectDeadlineHint: some View {
    if let project = deadlineProject, project.deadlineDate != nil || project.deadlineAt != nil {
      VStack(alignment: .leading, spacing: 5) {
        Label {
          Text("Не позже ") + Text(project.deadlineAt.map { $0.formatted(date: .abbreviated, time: .shortened) }
            ?? project.deadlineDate.flatMap(DateOnly.parse)?.formatted(date: .abbreviated, time: .omitted) ?? "")
            + Text(" — дедлайн проекта")
        } icon: { Image(systemName: "lock") }
        if deadlineExceedsProject { Text(deadlineLimitMessage) }
        else if !hasDeadline { Text("Без своего дедлайна задача получит срок проекта.") }
      }
      .font(.caption)
      .foregroundStyle(deadlineExceedsProject ? Color.red : Color.secondary)
      .padding(.horizontal, 14).padding(.bottom, 10)
    }
  }
  private var inheritedTags: [UUID] {
    inheritedTagsOverride ?? input.parentID.flatMap { id in model.snapshot.tasks.first { $0.id == id }?.tagIDs } ?? []
  }
  private var projectChoices: [TaskRecord] {
    model.snapshot.tasks.filter { candidate in
      candidate.parentID == nil && candidate.id != presentation.taskID
        && (!candidate.completed || candidate.id == input.parentID)
        && (candidate.isProject == true || model.snapshot.tasks.contains { $0.parentID == candidate.id })
    }
  }
  private var hasChildren: Bool {
    presentation.taskID.map { id in model.snapshot.tasks.contains { $0.parentID == id } } ?? false
  }
  private func persistLinks(_ updated: TaskLinks) async throws {
    guard !isReadOnly else { return }
    guard let id = presentation.taskID else { return }
    guard let task = model.snapshot.tasks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
    var value = TaskInput(task)
    value.description = try updated.stored()
    try await model.mutate(.task(id, value))
    input.description = value.description
    savedInput.description = value.description
  }
  private func taskValue() throws -> TaskInput {
    if deadlineExceedsProject { throw TrackerError.validation(deadlineLimitMessage) }
    var value = input
    value.title = value.title.trimmingCharacters(in: .whitespacesAndNewlines)
    value.plannedAt = hasPlan && hasPlanTime ? planned : nil
    value.plannedDate = hasPlan && !hasPlanTime ? DateOnly.string(planned) : nil
    value.durationMinutes = hasDuration ? duration : nil
    value.deadlineDate = hasDeadline && !hasDeadlineTime ? DateOnly.string(deadline) : nil
    value.deadlineAt = hasDeadline && hasDeadlineTime ? deadline : nil
    value.reminderMode = reminderMode
    value.reminderMinutesBefore = reminderMinutesBefore
    value.description = try links.stored(adding: urlDraft)
    value.recurrence = nil; value.clearRecurrence = nil; value.recurrenceScope = recurrenceScope
    if let rule = recurrenceRule {
      if rule != originalRecurrence?.rule || recurrenceScope == "future" {
        var configured = rule
        if originalRecurrence != nil { configured.id = recurrenceEditID }
        if rule == originalRecurrence?.rule, let originalRecurrence {
          configured.startDate = recurrenceStartDate ?? originalRecurrence.date
          if let count = configured.count { configured.count = max(1, count - originalRecurrence.index) }
        }
        configured.startDate = recurrenceStartDate ?? configured.startDate
        value.recurrence = configured.normalized
      }
    } else if originalRecurrence != nil {
      value.clearRecurrence = true
      value.recurrenceScope = nil
    }

    if let parent = projectDeadlineOverride {
      return TaskDeadlineInheritance.constraining(value, to: parent, timeZone: model.snapshot.user.timeZone)
    }
    return TaskDeadlineInheritance.resolving(value, in: model.snapshot)
  }
  private func persistTask(onlyIfChanged: Bool) async throws {
    guard !isReadOnly else { return }
    let value = try taskValue()
    let changed = try TaskEditorChanges.hasChanges(value, from: savedInput)
    if !onlyIfChanged || isCreating || changed {
      try TrackerRules.validate(value, id: presentation.taskID, in: model.snapshot)
      if reminderMode != .none,
        let fireDate = TaskReminder.fireDate(
          for: TaskRecord(input: value), dateOnlyMinutes: ReminderPreferences.dateOnlyMinutes),
        fireDate <= .now
      {
        let previous = presentation.taskID.flatMap { id in
          model.snapshot.tasks.first { $0.id == id }
        }
        if previous == nil || previous?.reminderMode != reminderMode
          || previous?.reminderMinutesBefore != reminderMinutesBefore
          || previous?.plannedAt != value.plannedAt || previous?.plannedDate != value.plannedDate || previous?.deadlineAt != value.deadlineAt
          || previous?.deadlineDate != value.deadlineDate
        {
          throw TrackerError.validation(
            "Время напоминания уже прошло. Выбери будущее время или отключи напоминание.")
        }
      }
      if let draftSave {
        try draftSave(value)
        savedInput = value
        return
      }
      var permissionWarning: String?
      do { try await model.alertScheduler.prepare(reminderMode) } catch {
        permissionWarning = model.friendly(error)
      }
      guard !isReadOnly else { return }
      try await model.mutate(.task(presentation.taskID, value))
      savedInput = value
      if let permissionWarning { model.reminderWarning = permissionWarning }
    }
    if let id = presentation.taskID,
      (!comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !commentImages.isEmpty) {
      try await writeDraftAttachments(id)
      comment = ""
      commentImages = []
      editingCommentID = nil
    }
  }
  private func deleteOccurrence(future: Bool) async {
    guard let id = presentation.taskID else { return }
    do {
      if future { try await model.mutate(.recurrenceAction(id, "deleteFuture")) }
      else { try await model.mutate(.deleteTask(id)) }
      dismissEditor()
    } catch { errorMessage = UserFacingErrors.message(error) }
  }
  private func save(onlyIfChanged: Bool = true) async {
    guard !saving, !noteSaving, !attachmentSaving else { return }
    if isReadOnly { dismissEditor(); return }
    if originalRecurrence != nil, recurrenceRule != nil, recurrenceScope == nil,
      presentation.taskID.flatMap({ id in model.snapshot.tasks.first { $0.id == id }?.completed }) != true {
      do {
        if try TaskEditorChanges.hasChanges(taskValue(), from: savedInput) {
          recurrenceSaveOnlyIfChanged = onlyIfChanged; showRecurrenceScope = true; return
        }
      } catch { errorMessage = UserFacingErrors.message(error); return }
    }

    saving = true
    defer { saving = false }
    do {
      try await persistTask(onlyIfChanged: onlyIfChanged)
      dismissEditor()
    } catch { errorMessage = UserFacingErrors.message(error) }
  }
  private func reloadAfterUndo(force: Bool = false) {
    guard let id = presentation.taskID else { return }
    guard let task = model.snapshot.tasks.first(where: { $0.id == id }) else {
      dismissEditor()
      return
    }
    let value = TaskInput(task)
    guard force || value != savedInput else { return }
    input = value
    savedInput = value
    links = TaskLinks(stored: value.description)
    hasDeadline = value.deadlineAt != nil || value.deadlineDate != nil
    hasDeadlineTime = value.deadlineAt != nil
    deadline = value.deadlineAt ?? value.deadlineDate.flatMap(DateOnly.parse) ?? .now
    hasPlan = value.hasPlanning
    hasPlanTime = value.plannedAt != nil
    planned = value.plannedAt ?? value.plannedDate.flatMap(DateOnly.parse) ?? .now
    hasDuration = value.durationMinutes != nil
    duration = value.durationMinutes ?? 60
    reminderMode = value.reminderMode ?? .none
    reminderMinutesBefore = value.reminderMinutesBefore ?? 0
  }
  private func handleShortcut(_ shortcut: AppShortcut) -> Bool {
    if isReadOnly {
      switch shortcut {
      case .submit, .close: dismissEditor(); return true
      case .unplan, .project, .links: return true
      default: break
      }
    }
    switch shortcut {
    case .submit:
      guard !input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return true }
      Task { await save() }
    case .close:
      if !saving && !noteSaving { dismissEditor() }
    case .links:
      urlFocusRequest += 1
    case .sidebar:
      NotificationCenter.default.post(name: .appShortcut, object: shortcut)
    case .search, .newInboxTask, .previousSection:
      Task { await forwardShortcut(shortcut) }
    case .unplan:
      if presentation.taskID == nil {
        hasPlan = false
        input.plannedAt = nil
          input.plannedDate = nil
      } else { Task { await taskAction(shortcut) } }
    case .complete, .delete, .project, .togglePlan:
      if presentation.taskID != nil { Task { await taskAction(shortcut) } }
    default: return false
    }
    return true
  }
  private func forwardShortcut(_ shortcut: AppShortcut) async {
    guard !saving, !noteSaving, !attachmentSaving else { return }
    saving = true
    defer { saving = false }
    do {
      if !isReadOnly && (!isCreating || !input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
        try await persistTask(onlyIfChanged: true)
      }
      dismissEditor()
      DispatchQueue.main.async { NotificationCenter.default.post(name: .appShortcut, object: shortcut) }
    } catch { errorMessage = UserFacingErrors.message(error) }
  }
  private func taskAction(_ action: AppShortcut) async {
    guard !saving, !noteSaving, !attachmentSaving, model.canEdit, let id = presentation.taskID else { return }
    guard !readOnlyOverride || isCompleted else { return }
    saving = true
    defer { saving = false }
    do {
      switch action {
      case .complete:
        if isCompleted { try await model.mutate(.completed(id, false)) }
        else {
          try await model.groupedUndo {
            try await persistTask(onlyIfChanged: true)
            try await model.mutate(.completed(id, true))
          }
        }
        dismissEditor()
      case .delete:
        if originalRecurrence != nil { confirmDelete = true }
        else { try await model.deleteProjectAndWait(id); dismissEditor() }
      case .unplan, .togglePlan:
        guard let task = model.snapshot.tasks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
        if isReadOnly {
          if action == .togglePlan, let date = task.plannedAt ?? task.plannedDate.flatMap(DateOnly.parse) {
            dismissEditor()
            model.calendarFocus = CalendarTaskFocus(taskID: id, date: date)
          }
          return
        }
        if action == .unplan || hasPlan {
          if task.hasPlanning {
            try await model.mutate(.task(id, CalendarTaskNavigation.unschedule(task)))
          }
          hasPlan = false
          input.plannedAt = nil
          input.plannedDate = nil
          savedInput.plannedAt = nil
          savedInput.plannedDate = nil
          if task.plannedAt != nil { hasDuration = false; savedInput.durationMinutes = nil }
          if action == .togglePlan && saveOnOutside { dismissEditor() }
        } else {
          let date = Date.now
          try await model.groupedUndo {
            try await persistTask(onlyIfChanged: true)
            guard let current = model.snapshot.tasks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
            if let value = CalendarTaskNavigation.planIfNeeded(current, now: date) {
              try await model.mutate(.task(id, value))
            }
          }
          dismissEditor()
          model.calendarFocus = CalendarTaskFocus(taskID: id, date: date)
        }
      case .project:
        guard !isReadOnly else { return }
        guard input.parentID == nil else { return }
        let isProject = input.isProject == true || model.snapshot.tasks.contains { $0.parentID == id }
        if isProject {
          try await model.groupedUndo {
            try await persistTask(onlyIfChanged: true)
            try await model.dissolveProjectAndWait(id)
          }
          input.isProject = false
          savedInput.isProject = false
        } else {
          input.isProject = true
          input.listID = nil
          hasPlan = false
          hasDuration = false
          reminderMode = .none
          reminderMinutesBefore = 0
          try await persistTask(onlyIfChanged: true)
          dismissEditor()
          model.projectRevealRequest = ProjectFocus(projectID: id)
        }
      default: break
      }
    } catch { errorMessage = UserFacingErrors.message(error) }
  }
  private func writeDraftAttachments(_ taskID: UUID) async throws {
    guard !isReadOnly else { return }
    try await NoteAttachmentWriter.save(model: model, taskID: taskID, commentID: editingCommentID,
      text: comment, images: commentImages) { saved in
      editingCommentID = saved?.id
      let metadata = Dictionary(uniqueKeysWithValues: (saved?.images ?? []).map { ($0.id, $0) })
      commentImages = commentImages.map { metadata[$0.id] ?? $0 }
    }
  }
  private func saveAttachmentsImmediately() {
    guard !isReadOnly, presentation.taskID != nil else { return }
    attachmentDirty = true
    guard !attachmentSaving else { return }
    attachmentBaseline = Set(model.snapshot.comments.map(\.id))
    attachmentSaving = true
    let interaction = NoteAttachmentInteraction(); interaction.begin()
    Task {
      defer { attachmentSaving = false; interaction.end() }
      while attachmentDirty {
        attachmentDirty = false
        do { if let id = presentation.taskID { try await writeDraftAttachments(id) } }
        catch { errorMessage = UserFacingErrors.message(error); break }
      }
    }
  }
  private func removeSavedAttachment(_ imageID: UUID, from note: CommentRecord) {
    guard !isReadOnly, !attachmentSaving, !noteSaving else { return }
    let interaction = NoteAttachmentInteraction(); interaction.begin()
    noteSaving = true
    Task {
      defer { noteSaving = false; interaction.end() }
      do {
        try await NoteAttachmentWriter.save(model: model, taskID: note.taskID, commentID: note.id,
          text: note.text, images: note.images.filter { $0.id != imageID }, saved: { _ in })
      } catch { errorMessage = UserFacingErrors.message(error) }
    }
  }
  private func saveNote(_ id: UUID) async {
    let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !isReadOnly, !noteSaving, !attachmentSaving, (!text.isEmpty || !commentImages.isEmpty), model.canEditCollections else { return }
    noteSaving = true
    defer { noteSaving = false }
    do {
      try await writeDraftAttachments(id)
      comment = ""
      commentImages = []
      editingCommentID = nil
    } catch { errorMessage = UserFacingErrors.message(error) }
  }
  private func comments(_ id: UUID) -> some View {
    inspectorSection("Заметки") {
      if let note = links.legacyNote {
        VStack(alignment: .leading, spacing: 6) {
          Text("Сохранённая заметка").font(.caption).foregroundStyle(.secondary)
          Text(WebLinks.attributed(note)).tint(Color.accent).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }.padding(12)
      }
      ForEach(
        model.snapshot.comments.filter { item in
          item.taskID == id && (isReadOnly || (item.id != editingCommentID
            && !(attachmentSaving && editingCommentID == nil && !attachmentBaseline.contains(item.id))
            && !item.images.contains { image in commentImages.contains { $0.id == image.id } }))
        }.sorted { $0.createdAt < $1.createdAt }
      ) { item in
        VStack(alignment: .leading, spacing: 8) {
          Text(WebLinks.attributed(item.text)).tint(Color.accent)
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
          NoteImageGallery(model: model, images: item.images, commentID: item.id,
            remove: isReadOnly ? nil : { imageID in removeSavedAttachment(imageID, from: item) })
          HStack {
            Text(item.createdAt.formatted(.dateTime.day().month().hour().minute())).font(.caption)
              .foregroundStyle(.secondary)
            Spacer()
            if !isReadOnly {
            Button("Изменить") {
              editingCommentID = item.id
              comment = item.text
              commentImages = item.images
            }.font(.caption).buttonStyle(.plain)
            Button("Удалить", role: .destructive) { model.perform(.deleteComment(item.id)) }.font(
              .caption
            ).buttonStyle(.plain)
            }
          }.disabled(!model.canEditCollections || noteSaving || attachmentSaving)
        }.padding(12)
      }
      if !isReadOnly {
      VStack(alignment: .leading, spacing: 6) {
        NoteTextInput(text: $comment, submit: { Task { await save() } }, pastedImage: { image in
          do { commentImages = try NoteFileImport.appending(image, to: commentImages); saveAttachmentsImmediately() }
          catch { errorMessage = UserFacingErrors.message(error) }
        }, reportError: { errorMessage = $0 })
        NoteImagesEditor(model: model, images: $commentImages, commentID: editingCommentID, saving: attachmentSaving, didChange: saveAttachmentsImmediately) {
          errorMessage = $0
        }
      }.padding(.horizontal, 12).padding(.vertical, 8)
      if editingCommentID != nil || (!comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !commentImages.isEmpty) {
      HStack {
        if editingCommentID != nil {
          Button("Отменить правку") {
            editingCommentID = nil
            comment = ""
            commentImages = []
          }.disabled(attachmentSaving)
        }
        Spacer()
        Button(editingCommentID == nil ? "Добавить заметку" : "Сохранить заметку") {
          Task { await saveNote(id) }
        }.disabled(
          !model.canEditCollections || noteSaving || attachmentSaving || (comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && commentImages.isEmpty))
      }.font(.caption).controlSize(.small).padding(.horizontal, 12).padding(.bottom, 8)
      }
      }
    }
  }
}

struct TaskInspectorGlass: ViewModifier {
  @Environment(\.colorScheme) private var colorScheme
  @ViewBuilder func body(content: Content) -> some View {
    if #available(macOS 26.0, iOS 26.0, *) {
      #if os(macOS)
      content.glassEffect(
        .regular.tint(colorScheme == .dark ? Color.black.opacity(0.12) : Color.black.opacity(0.06)),
        in: RoundedRectangle(cornerRadius: 20))
      #else
      content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))
      #endif
    } else {
      content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
  }
}
