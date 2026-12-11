import LockedInData
import LockedInDomain
import SwiftUI
#if os(macOS)
import AppKit
#endif

struct ProjectEditor: View {
  @Bindable var model: AppModel
  let presentation: TaskPresentation
  private let originalChildren: [ProjectTaskDraft]
  private let originalNotes: [ProjectNoteDraft]
  @Environment(\.dismiss) private var dismiss
  @State private var input: ProjectInput
  @State private var drafts: [ProjectTaskDraft]
  @State private var notes: [ProjectNoteDraft]
  @State private var noteDraft = ""
  @State private var noteDraftImages: [NoteImage] = []
  @State private var links: TaskLinks
  @State private var urlDraft = ""
  @State private var hasDeadline: Bool
  @State private var hasDeadlineTime: Bool
  @State private var deadline: Date
  @State private var savedProjectID: UUID?
  @State private var quickTitle = ""
  @State private var quickTags: [UUID] = []
  @State private var quickFocused = false
  @State private var editingDraft: ProjectDraftSelection?
  @State private var planningTaskID: UUID?
  @State private var saving = false
  @State private var attachmentSaving = false
  @State private var attachmentQueue: [UUID] = []
  @State private var immediateNoteIDs: Set<UUID> = []
  @State private var errorMessage: String?
  @State private var viewportHeight: CGFloat = 0
  @FocusState private var titleFocused: Bool
  private let quickTarget = "project-composer-quick-entry"
  private var initial: ProjectInput {
    ProjectInput(title: presentation.input.title, tagIDs: presentation.input.tagIDs,
      deadlineDate: presentation.input.deadlineDate, deadlineAt: presentation.input.deadlineAt,
      description: presentation.input.description)
  }
  private var isReadOnly: Bool {
    savedProjectID.flatMap { id in model.snapshot.tasks.first { $0.id == id }?.completed } == true
  }
  private func isPersistedCompleted(_ draft: ProjectTaskDraft) -> Bool {
    draft.taskID.flatMap { id in model.snapshot.tasks.first { $0.id == id }?.completed } == true
  }
  private var completedChildIDs: Set<UUID> {
    Set(drafts.compactMap { draft in isPersistedCompleted(draft) ? draft.taskID : nil })
  }
  private var hasChanges: Bool {
    input != initial || drafts != originalChildren || notes != originalNotes
      || !quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !noteDraftImages.isEmpty
      || !urlDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  init(model: AppModel, presentation: TaskPresentation) {
    self.model = model
    self.presentation = presentation
    let children = model.orderedTasks(model.snapshot.currentTasks.filter {
      presentation.taskID != nil && $0.parentID == presentation.taskID
    }).map(ProjectTaskDraft.init)
    originalChildren = children
    let projectNotes = model.snapshot.comments.filter {
      presentation.taskID != nil && $0.taskID == presentation.taskID
    }.sorted { $0.createdAt < $1.createdAt }.map(ProjectNoteDraft.init)
    originalNotes = projectNotes
    _notes = State(initialValue: projectNotes)
    _links = State(initialValue: TaskLinks(stored: presentation.input.description))
    _hasDeadline = State(initialValue: presentation.input.deadlineDate != nil || presentation.input.deadlineAt != nil)
    _hasDeadlineTime = State(initialValue: presentation.input.deadlineAt != nil)
    _deadline = State(initialValue: presentation.input.deadlineAt ?? presentation.input.deadlineDate.flatMap(DateOnly.parse) ?? .now)
    _drafts = State(initialValue: children)
    _savedProjectID = State(initialValue: presentation.taskID)
    _input = State(initialValue: ProjectInput(title: presentation.input.title, tagIDs: presentation.input.tagIDs,
      deadlineDate: presentation.input.deadlineDate, deadlineAt: presentation.input.deadlineAt,
      description: presentation.input.description))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text(presentation.taskID == nil ? "Новый проект" : "Проект")
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          TextField("Название проекта", text: $input.title)
            .font(.system(size: 26, weight: .semibold, design: .rounded))
            .textFieldStyle(.plain).lineLimit(1...4).focused($titleFocused)
            .submitLabel(.done).onSubmit { Task { await save() } }.disabled(isReadOnly)
          tagsMenu(selection: $input.tagIDs, placeholder: "# теги проекта").disabled(isReadOnly)
          deadlineFields.disabled(isReadOnly)
          notesSection
          VStack(alignment: .leading, spacing: 8) {
            Text("Ссылки").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Group {
              if isReadOnly { TaskReadOnlyLinks(links: links) }
              else {
                TaskLinksField(links: $links, draft: $urlDraft, onSave: { updated in
                  guard !isReadOnly else { return }
                  input.description = try updated.stored()
                })
              }
            }
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
          }
          Divider().padding(.vertical, 3)
          HStack {
            Text("Задачи проекта").font(.headline)
            Spacer()
            Text("\(drafts.count) задач").font(.caption).foregroundStyle(.secondary)
          }
          VStack(spacing: 7) {
            ForEach($drafts) { $draft in
              ProjectDraftRow(model: model, draft: $draft, planningTaskID: $planningTaskID,
                readOnly: isReadOnly || isPersistedCompleted(draft), edit: { editingDraft = ProjectDraftSelection(id: draft.id) },
                remove: { remove(draft.id) })
            }
            if !isReadOnly {
            quickEntry
              .id(quickTarget)
              .background {
                GeometryReader { geometry in
                  Color.clear
                    .onChange(of: geometry.frame(in: .named("project-composer"))) { _, frame in
                      if quickFocused && viewportHeight > 0 && frame.maxY > viewportHeight - 8 {
                        withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(quickTarget, anchor: .bottom) }
                      }
                    }
                }
              }
            }
          }
          EditorFooter(message: errorMessage)
        }.padding(20)
      }
      .coordinateSpace(name: "project-composer")
      .background {
        GeometryReader { geometry in
          Color.clear.onAppear { viewportHeight = geometry.size.height }
            .onChange(of: geometry.size.height) { _, height in viewportHeight = height }
        }
      }
      }
      Divider()
      HStack {
        Button("Закрыть", action: finishOutside).buttonStyle(.plain).foregroundStyle(.secondary)
          .keyboardShortcut(.cancelAction).disabled(saving)
        Spacer()
        if isReadOnly {
          Button("Вернуть в работу") { Task { await projectAction(.complete) } }
            .buttonStyle(.borderedProminent).disabled(saving || attachmentSaving || !model.canEdit)
          Button("Удалить", role: .destructive) { Task { await projectAction(.delete) } }
            .disabled(saving || attachmentSaving || !model.canEdit)
        } else {
          Button("Готово") { Task { await save() } }
            .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
            .disabled(saving || !model.canEdit || input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }.padding(16)
    }
    .modifier(TaskInspectorGlass())
    .onAppear { titleFocused = presentation.taskID == nil }
    .onChange(of: isReadOnly) { _, readOnly in
      if readOnly { reloadReadOnlyProject() }
    }
    .onChange(of: completedChildIDs) { previous, _ in
      refreshCompletedDrafts(previouslyCompleted: previous)
    }
    .onChange(of: input.tagIDs) { old, _ in refreshDraftTags(previousProjectTags: old) }
    .onChange(of: hasDeadline) { _, _ in updateDeadline() }
    .onChange(of: hasDeadlineTime) { _, _ in updateDeadline() }
    .onChange(of: deadline) { _, _ in updateDeadline() }
    .sheet(item: $editingDraft, onDismiss: { refreshCompletedDrafts() }) { selection in
      if let draft = drafts.first(where: { $0.id == selection.id }) {
        if let taskID = draft.taskID, let task = model.snapshot.tasks.first(where: { $0.id == taskID }),
          isReadOnly || task.completed {
          TaskEditor(model: model, presentation: TaskPresentation(taskID: task.id, input: TaskInput(task)),
            readOnly: isReadOnly)
        } else {
          TaskEditor(model: model, presentation: TaskPresentation(input: draft.input), draftSave: { value in
            guard !isReadOnly, !isPersistedCompleted(draft) else { return }
            guard let index = drafts.firstIndex(where: { $0.id == selection.id }) else { throw TrackerError.notFound }
            drafts[index].input = value
          }, inheritedTagIDs: input.tagIDs, projectDeadline: deadlineInput,
            readOnly: isReadOnly || isPersistedCompleted(draft))
        }
      }
    }
    .disabled(saving)
    .dismissOnOutsideClick(enabled: !saving && !attachmentSaving && editingDraft == nil && planningTaskID == nil, perform: finishOutside)
    .background {
      AppShortcutHandler(priority: 100, enabled: !saving && !attachmentSaving && editingDraft == nil && planningTaskID == nil,
        submitDatePickerOnReturn: true, submitOnReturn: true, handle: handleShortcut).allowsHitTesting(false)
    }
    .interactiveDismissDisabled(saving || attachmentSaving)
    #if os(macOS)
    .background { MacTaskBackgroundScrollLock().allowsHitTesting(false) }
    .frame(width: 760, height: 650)
    #else
    .presentationDetents([.large]).presentationDragIndicator(.visible)
    .background {
      TaskSwipeDismiss(enabled: !saving && !attachmentSaving && editingDraft == nil && planningTaskID == nil,
        attempt: finishOutside).allowsHitTesting(false)
    }
    #endif
  }
  private var deadlineFields: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label("Дедлайн проекта", systemImage: "calendar")
          .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        Spacer()
        Toggle("Дедлайн проекта", isOn: $hasDeadline).labelsHidden().toggleStyle(.switch).controlSize(.small)
      }
      if hasDeadline {
        HStack(spacing: 12) {
          DeadlineDatePicker("Дата", selection: $deadline, displayedComponents: .date).labelsHidden()
          if hasDeadlineTime {
            #if os(iOS)
            DeadlineDatePicker("Время", selection: $deadline, displayedComponents: .hourAndMinute)
              .labelsHidden().datePickerStyle(.compact)
            #else
            DeadlineDatePicker("Время", selection: $deadline, displayedComponents: .hourAndMinute).labelsHidden()
            #endif
          }
          Spacer(minLength: 0)
          Toggle("Время", isOn: $hasDeadlineTime).toggleStyle(.switch).controlSize(.small)
        }
      }
    }.padding(12).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
  }
  private var notesSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Заметки").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      VStack(alignment: .leading, spacing: 10) {
        if let legacyNote = links.legacyNote {
          Text(WebLinks.attributed(legacyNote)).font(.callout).textSelection(.enabled)
        }
        if isReadOnly, let taskID = savedProjectID {
          TaskReadOnlyNotes(model: model, taskID: taskID)
        } else {
        ForEach($notes) { $note in
          VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
              NoteTextInput(text: $note.text, placeholder: "Заметка", submit: { Task { await save() } },
                pastedImage: { image in
                  do { note.images = try NoteFileImport.appending(image, to: note.images); saveProjectAttachments(note.id) }
                  catch { errorMessage = UserFacingErrors.message(error) }
                },
                reportError: { errorMessage = $0 })
              Button { notes.removeAll { $0.id == note.id } } label: {
                Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary)
              }.buttonStyle(.plain).accessibilityLabel("Удалить заметку").disabled(attachmentSaving)
            }
            NoteImagesEditor(model: model, images: $note.images, commentID: note.commentID, saving: attachmentSaving, didChange: { saveProjectAttachments(note.id) }) { errorMessage = $0 }
          }
        }
        NoteTextInput(text: $noteDraft, submit: { Task { await save() } },
          pastedImage: { image in
            do { noteDraftImages = try NoteFileImport.appending(image, to: noteDraftImages); saveProjectAttachments(nil) }
            catch { errorMessage = UserFacingErrors.message(error) }
          },
          reportError: { errorMessage = $0 })
        NoteImagesEditor(model: model, images: $noteDraftImages, saving: attachmentSaving, didChange: { saveProjectAttachments(nil) }) { errorMessage = $0 }
        if !noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !noteDraftImages.isEmpty {
          Button(action: appendNote) { Label("Добавить заметку", systemImage: "plus.circle.fill") }
            .font(.caption).buttonStyle(.plain).foregroundStyle(Color.accent)
        }
        }
      }.padding(12).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
    }
  }
  private func writeProjectAttachments(_ noteID: UUID, projectID: UUID) async throws {
    guard !isReadOnly else { return }
    guard let note = notes.first(where: { $0.id == noteID }) else { return }
    try await NoteAttachmentWriter.save(model: model, taskID: projectID, commentID: note.commentID,
      text: note.text, images: note.images) { saved in
      if let saved { immediateNoteIDs.insert(saved.id) }
      guard let index = notes.firstIndex(where: { $0.id == noteID }) else { return }
      notes[index].commentID = saved?.id
      let metadata = Dictionary(uniqueKeysWithValues: (saved?.images ?? []).map { ($0.id, $0) })
      notes[index].images = notes[index].images.map { metadata[$0.id] ?? $0 }
    }
  }
  private func saveProjectAttachments(_ noteID: UUID?) {
    guard !isReadOnly else { return }
    let id: UUID
    if let noteID { id = noteID }
    else {
      appendNote()
      guard let last = notes.last else { return }
      id = last.id
    }
    if !attachmentQueue.contains(id) { attachmentQueue.append(id) }
    guard !attachmentSaving else { return }
    attachmentSaving = true
    let interaction = NoteAttachmentInteraction(); interaction.begin()
    Task {
      defer { attachmentSaving = false; interaction.end() }
      do {
        let projectID: UUID
        if let savedProjectID { projectID = savedProjectID }
        else {
          try TrackerRules.name(input.title.trimmingCharacters(in: .whitespacesAndNewlines))
          projectID = try await model.saveProject(nil, input: input)
          savedProjectID = projectID
        }
        while !attachmentQueue.isEmpty {
          try await writeProjectAttachments(attachmentQueue.removeFirst(), projectID: projectID)
        }
      } catch { attachmentQueue = []; errorMessage = UserFacingErrors.message(error) }
    }
  }
  private func appendNote() {
    guard !isReadOnly else { return }
    let text = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty || !noteDraftImages.isEmpty else { return }
    notes.append(ProjectNoteDraft(text: text, images: noteDraftImages))
    noteDraft = ""
    noteDraftImages = []
  }
  private func updateDeadline() {
    guard !isReadOnly else { return }
    input.deadlineDate = hasDeadline && !hasDeadlineTime ? DateOnly.string(deadline) : nil
    input.deadlineAt = hasDeadline && hasDeadlineTime ? deadline : nil
  }
  private var deadlineInput: TaskInput {
    TaskInput(deadlineDate: input.deadlineDate, deadlineAt: input.deadlineAt)
  }
  private var quickEntry: some View {
    HStack(alignment: .top, spacing: 9) {
      Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 2]))
        .foregroundStyle(.secondary.opacity(0.6)).frame(width: 17, height: 17).padding(.top, 2)
      VStack(alignment: .leading, spacing: 6) {
        QuickTaskTitleInput(title: $quickTitle, focused: $quickFocused, submit: { Task { await save() } })
          .submitLabel(.done)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityLabel("Новая задача проекта")
        if quickFocused || !quickTitle.isEmpty {
          HStack {
            tagsMenu(selection: $quickTags, placeholder: "# тег", inherited: input.tagIDs)
            Spacer()
            Button(action: appendQuickTask) { Image(systemName: "arrow.up.circle.fill") }
              .buttonStyle(.plain).foregroundStyle(Color.accent)
              .disabled(quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
              .accessibilityLabel("Добавить задачу в проект")
          }
        }
      }
    }.padding(12).frame(minHeight: 44)
      .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
      .contentShape(RoundedRectangle(cornerRadius: 12)).onTapGesture { quickFocused = true }
  }
  private func tagsMenu(selection: Binding<[UUID]>, placeholder: String, inherited: [UUID] = []) -> some View {
    Menu {
      if model.snapshot.tags.isEmpty { Text("Пока нет тегов") }
      ForEach(model.snapshot.tags) { tag in
        Toggle(tag.name, isOn: Binding(get: { selection.wrappedValue.contains(tag.id) || inherited.contains(tag.id) }, set: { selected in
          selection.wrappedValue.removeAll { $0 == tag.id }
          if selected { selection.wrappedValue.append(tag.id) }
        })).disabled(inherited.contains(tag.id))
      }
    } label: {
      if selection.wrappedValue.isEmpty && inherited.isEmpty { Text(placeholder).foregroundStyle(.secondary) }
      else { TaskTagStyle.label(model.snapshot.tags.filter { selection.wrappedValue.contains($0.id) || inherited.contains($0.id) }) }
    }.font(.caption).menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
      .boundedTaskSelectionMenu(.tags, titles: model.snapshot.tags.map(\.name))
  }
  private func refreshDraftTags(previousProjectTags: [UUID]) {
    guard !isReadOnly else { return }
    for index in drafts.indices {
      guard !isPersistedCompleted(drafts[index]) else { continue }
      let own = drafts[index].input.ownTagIDs ?? drafts[index].input.tagIDs.filter { !previousProjectTags.contains($0) }
      drafts[index].input = TaskTagInheritance.applying(drafts[index].input, own: own, inherited: input.tagIDs)
    }
  }
  private func appendQuickTask() {
    let title = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !isReadOnly, !saving, !title.isEmpty else { return }
    drafts.append(ProjectTaskDraft(input: TaskDeadlineInheritance.constraining(TaskInput(title: title, tagIDs: TaskTagInheritance.union(quickTags, input.tagIDs), ownTagIDs: quickTags), to: deadlineInput, timeZone: model.snapshot.user.timeZone)))
    quickTitle = ""
    quickTags = []
    quickFocused = true
    errorMessage = nil
  }
  private func remove(_ id: UUID) {
    guard !isReadOnly, let draft = drafts.first(where: { $0.id == id }), !isPersistedCompleted(draft) else { return }
    drafts.removeAll { $0.id == id }
    if planningTaskID == id { planningTaskID = nil }
  }
  private func refreshCompletedDrafts(previouslyCompleted: Set<UUID> = []) {
    for index in drafts.indices {
      guard let taskID = drafts[index].taskID,
        let task = model.snapshot.tasks.first(where: { $0.id == taskID }),
        task.completed || previouslyCompleted.contains(taskID) else { continue }
      drafts[index] = ProjectTaskDraft(task)
    }
    drafts.removeAll { draft in
      guard let taskID = draft.taskID else { return false }
      return !model.snapshot.tasks.contains { $0.id == taskID }
    }
  }
  private func reloadReadOnlyProject() {
    guard let id = savedProjectID, let task = model.snapshot.tasks.first(where: { $0.id == id }) else { return }
    input = ProjectInput(title: task.title, tagIDs: task.tagIDs, deadlineDate: task.deadlineDate,
      deadlineAt: task.deadlineAt, description: task.description)
    links = TaskLinks(stored: task.description)
    hasDeadline = task.deadlineDate != nil || task.deadlineAt != nil
    hasDeadlineTime = task.deadlineAt != nil
    deadline = task.deadlineAt ?? task.deadlineDate.flatMap(DateOnly.parse) ?? .now
    drafts = model.orderedTasks(model.snapshot.currentTasks.filter { $0.parentID == id }).map(ProjectTaskDraft.init)
    quickTitle = ""; quickTags = []; quickFocused = false
    noteDraft = ""; noteDraftImages = []; urlDraft = ""
    editingDraft = nil; planningTaskID = nil
  }
  private func handleShortcut(_ shortcut: AppShortcut) -> Bool {
    switch shortcut {
    case .submit:
      if isReadOnly { dismiss(); return true }
      Task { await save() }
    case .close: finishOutside()
    case .togglePlan, .unplan, .links: break
    case .complete, .delete, .project:
      if isReadOnly && shortcut == .project { return true }
      Task { await projectAction(shortcut) }
    default: return false
    }
    return true
  }
  private func projectAction(_ shortcut: AppShortcut) async {
    guard !saving, !attachmentSaving, let id = savedProjectID, model.canEdit else { return }
    guard !isReadOnly || shortcut == .complete || shortcut == .delete else { return }
    saving = true
    defer { saving = false }
    do {
      try await model.groupedUndo {
        if shortcut == .delete { try await model.deleteProjectAndWait(id) }
        else if isReadOnly { try await model.mutate(.completed(id, false)) }
        else {
          try await persist()
          if shortcut == .project { try await model.dissolveProjectAndWait(id) }
          else { try await model.mutate(.completed(id, true)) }
        }
      }
      dismiss()
    } catch { errorMessage = model.friendly(error) }
  }
  private func finishOutside() {
    guard !saving, !attachmentSaving, !NoteAttachmentInteraction.isActive, editingDraft == nil, planningTaskID == nil else { return }
    if isReadOnly || !hasChanges || (savedProjectID == nil && input.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
      dismiss()
    } else { Task { await save() } }
  }
  private func persist() async throws {
    guard !isReadOnly else { return }
    // Include a final unsubmitted row when the user clicks Done.
    let title = quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    if !title.isEmpty {
      drafts.append(ProjectTaskDraft(input: TaskDeadlineInheritance.constraining(TaskInput(title: title, tagIDs: TaskTagInheritance.union(quickTags, input.tagIDs), ownTagIDs: quickTags), to: deadlineInput, timeZone: model.snapshot.user.timeZone)))
      quickTitle = ""; quickTags = []
    }
    appendNote()
    notes.removeAll { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.images.isEmpty }
    input.description = try links.stored(adding: urlDraft)
    links = TaskLinks(stored: input.description)
    urlDraft = ""
    updateDeadline()
    for index in drafts.indices {
      guard !isPersistedCompleted(drafts[index]) else { continue }
      drafts[index].input = TaskDeadlineInheritance.constraining(drafts[index].input, to: deadlineInput, timeZone: model.snapshot.user.timeZone)
    }
    if notes != originalNotes && model.isOffline { throw SyncConnectionError.connectionRequired }
    if notes.contains(where: { $0.text.count > 20000 }) {
      throw TrackerError.validation("Заметка должна содержать не больше 20000 символов.")
    }
    try TrackerRules.name(input.title.trimmingCharacters(in: .whitespacesAndNewlines))
    try TrackerRules.tags(input.tagIDs, in: model.snapshot)
    for draft in drafts {
      guard !isPersistedCompleted(draft) else { continue }
      var value = draft.input
      value.parentID = nil
      try TrackerRules.validate(value, id: draft.taskID, in: model.snapshot)
    }
    try await model.groupedUndo {
      let id = try await model.saveProject(savedProjectID, input: input)
      savedProjectID = id
      let kept = Set(drafts.compactMap(\.taskID))
      for old in originalChildren where old.taskID.map({ !kept.contains($0) }) == true {
        if let current = model.snapshot.tasks.first(where: { $0.id == old.taskID }), !current.completed, current.parentID == id {
          var value = TaskInput(current); value.parentID = nil
          try await model.mutate(.task(current.id, value))
        }
      }
      for index in drafts.indices {
        if let taskID = drafts[index].taskID,
          let existing = model.snapshot.tasks.first(where: { $0.id == taskID }), existing.completed {
          drafts[index] = ProjectTaskDraft(existing)
          continue
        }
        var value = drafts[index].input
        value.parentID = id
        let task: TaskRecord
        if let existing = model.snapshot.tasks.first(where: { $0.id == drafts[index].taskID }),
          try !TaskEditorChanges.hasChanges(value, from: TaskInput(existing)) {
          task = existing
        } else {
          guard case .task(let saved) = try await model.mutate(.task(drafts[index].taskID, value)) else {
            throw TrackerError.notFound
          }
          task = saved
        }
        drafts[index].taskID = task.id
        drafts[index].input = TaskInput(task)
        if task.completed != drafts[index].completed {
          try await model.mutate(.completed(task.id, drafts[index].completed))
        }
      }
      let keptNotes = Set(notes.compactMap(\.commentID))
      let previousNoteIDs = Set(originalNotes.compactMap(\.commentID)).union(immediateNoteIDs)
      for commentID in previousNoteIDs where !keptNotes.contains(commentID) {
        if model.snapshot.comments.contains(where: { $0.id == commentID }) {
          try await model.mutate(.deleteComment(commentID))
        }
      }
      for index in notes.indices {
        let text = notes[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let current = model.snapshot.comments.first(where: { $0.id == notes[index].commentID }), current.text == text, current.images == notes[index].images {
          continue
        }
        let noteID = notes[index].id
        try await writeProjectAttachments(noteID, projectID: id)
      }
    }
  }
  private func save() async {
    guard !saving, !attachmentSaving else { return }
    if isReadOnly || !hasChanges { dismiss(); return }
    saving = true
    defer { saving = false }
    do {
      try await persist()
      dismiss()
    } catch { errorMessage = model.friendly(error) }
  }
}
