import LockedInDomain
import SwiftUI

struct TaskListScreen: View {
  @Bindable var model: AppModel
  let destination: Destination
  var search: String
  var showCompleted: Bool
  var open: (TaskRecord) -> Void
  var create: () -> Void
  @State private var taskDragSession = BoardReorderSession(kind: .task)
  private var tasks: [TaskRecord] {
    model.orderedTasks(
      destination.tasks(in: model.snapshot).filter {
        (showCompleted || destination == .completed || !$0.completed)
          && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
            || ($0.description?.localizedCaseInsensitiveContains(search) ?? false))
      }
    ).sorted { left, right in
      if left.completed != right.completed { return !left.completed }
      return false
    }
  }
  private var hasQuickEntry: Bool { destination == .today || destination == .inbox }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 5) {
          Text(
            destination == .today
              ? Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)) : subtitle
          )
          .font(.subheadline).foregroundStyle(.secondary)
          Text("\(tasks.count) задач").font(.largeTitle.bold())
        }
        Spacer()
        Button(action: create) { Label("Добавить", systemImage: "plus") }.buttonStyle(
          .borderedProminent
        )
        .disabled(!model.canEdit)
      }.padding(24)
      if tasks.isEmpty && !hasQuickEntry {
        EmptyState(
          symbol: search.isEmpty ? "checklist" : "magnifyingglass",
          title: search.isEmpty ? "Здесь пока спокойно" : "Ничего не найдено",
          message: search.isEmpty
            ? "Запиши первую задачу. Для начала достаточно названия."
            : "Попробуй другое название или очисти поиск.",
          action: search.isEmpty && model.canEdit ? create : nil)
      } else if destination == .overdue {
        ScrollView {
          LazyVStack(spacing: 6) {
            TaskReorderGroup(model: model, tasks: tasks, session: taskDragSession, open: open,
              restrictedMenu: true)
          }.padding(.horizontal, 16).padding(.vertical, 8)
        }.refreshable { await model.refresh() }
      } else {
        ScrollViewReader { proxy in
        #if os(iOS)
        ScrollView {
          LazyVStack(spacing: 6) {
            taskCards
            quickEntry(proxy)
          }.padding(.horizontal, 16).padding(.vertical, 8)
        }.refreshable { await model.refresh() }
        #else
        List {
          taskCards
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
          quickEntry(proxy)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }.listStyle(.plain).refreshable { await model.refresh() }
        #endif
        }
      }
    }.onDisappear { taskDragSession.reset() }
  }
  private var taskCards: some View {
    TaskReorderGroup(model: model, tasks: tasks, session: taskDragSession, open: open,
      reorderEnabled: destination != .completed,
      newestCompletedFirst: destination == .completed)
  }
  @ViewBuilder private func quickEntry(_ proxy: ScrollViewProxy) -> some View {
    if hasQuickEntry {
      QuickTaskCard(model: model, listID: nil, planForToday: destination == .today) {
        withAnimation(.easeOut(duration: 0.1)) {
          proxy.scrollTo(QuickTaskScrollTarget(listID: nil))
        }
      }.id(QuickTaskScrollTarget(listID: nil))
    }
  }
  private var subtitle: String {
    if destination == .overdue { return "Пропущенные планы и задачи с истёкшим дедлайном." }
    return destination == .inbox
      ? "Сначала запиши. Разберёшь потом." : "Одно место для всего, что важно."
  }
}

private struct MergedTaskCardKey: EnvironmentKey {
  static let defaultValue = false
}
private struct CenteredTaskInspectorKey: EnvironmentKey {
  static let defaultValue = true
}
extension EnvironmentValues {
  var mergedTaskCard: Bool {
    get { self[MergedTaskCardKey.self] }
    set { self[MergedTaskCardKey.self] = newValue }
  }
  var centeredTaskInspector: Bool {
    get { self[CenteredTaskInspectorKey.self] }
    set { self[CenteredTaskInspectorKey.self] = newValue }
  }
}

struct TaskRow: View {
  @Bindable var model: AppModel
  var task: TaskRecord
  var open: () -> Void
  var restrictedMenu = false
  var showsListStatus = false
  var showsCompletionDate = false
  @Environment(\.revealProject) private var revealProject
  @Environment(\.currentProjectID) private var currentProjectID
  @State private var showInspector = false
  @State private var confirmDelete = false
  @State private var projectEditor: TaskPresentation?
  @State private var completing = false
  private var displayedCompleted: Bool { task.completed || completing }
  @Environment(\.mergedTaskCard) private var mergedCard
  @Environment(\.isReorderPreview) private var isPreview
  @Environment(\.centeredTaskInspector) private var centeredInspector
  private func openInspector() {
    #if os(macOS)
      showInspector.toggle()
    #else
      open()
    #endif
  }
  private var isOverdue: Bool {
    guard !task.completed else { return false }
    if let date = task.deadlineAt { return date < .now }
    if let date = task.deadlineDate.flatMap(DateOnly.parse) {
      return date < Calendar.current.startOfDay(for: .now)
    }
    return false
  }
  var body: some View {
    VStack(alignment: .trailing, spacing: 4) {
    HStack(alignment: .top, spacing: 8) {
      Button {
        guard !completing else { return }
        if task.completed {
          model.perform(.completed(task.id, false))
        } else {
          withAnimation(.snappy(duration: 0.15, extraBounce: 0)) { completing = true }
          Task { @MainActor in
            do {
              try await Task.sleep(for: .milliseconds(180))
              try await model.mutate(.completed(task.id, true))
            } catch { model.errorMessage = model.friendly(error) }
            withAnimation(.smooth(duration: 0.12)) { completing = false }
          }
        }
      } label: {
        Image(systemName: displayedCompleted ? "checkmark.circle.fill" : "circle").font(
          .system(size: 17)
        )
        .foregroundStyle(displayedCompleted ? Color.accent : Color.secondary.opacity(0.6))
        .contentTransition(.symbolEffect(.replace))
      }.buttonStyle(.plain).disabled(!model.canEdit || completing).padding(.top, 2)
        .accessibilityLabel(task.completed ? "Вернуть в работу" : "Завершить задачу")
      VStack(alignment: .leading, spacing: 4) {
      Button(action: openInspector) {
        VStack(alignment: .leading, spacing: 3) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(task.title).font(.body.weight(.medium)).strikethrough(displayedCompleted)
              .foregroundStyle(task.completed ? .secondary : .primary)
            if let recurrence = task.recurrence {
              Image(systemName: "repeat").font(.caption).foregroundStyle(Color.accent).help(recurrence.rule.summary)
            }
            PendingSyncBadge(pending: model.visibleUnsyncedTaskIDs.contains(task.id))
            Spacer(minLength: 0)
            if task.deadlineDate != nil || task.deadlineAt != nil {
              Image(systemName: "flag.fill").font(.caption).foregroundStyle(.orange)
            }
          }
          if let date = task.deadlineAt ?? task.deadlineDate.flatMap(DateOnly.parse)
            ?? task.plannedAt ?? task.plannedDate.flatMap(DateOnly.parse) ?? task.recurrence.map({ $0.rule.date($0.date) })
          {
            Text(
              date.formatted(
                (task.deadlineDate != nil && task.deadlineAt == nil) || (task.plannedDate != nil && task.deadlineAt == nil) || (task.plannedAt == nil && task.deadlineAt == nil && task.recurrence != nil)
                  ? .dateTime.day().month() : .dateTime.day().month().hour().minute())
            )
            .font(.caption).foregroundStyle(isOverdue ? Color.red : Color.secondary)
          }
          if !task.tagIDs.isEmpty {
            TaskTagStyle.label(model.snapshot.tags.filter { task.tagIDs.contains($0.id) })
              .font(.caption).lineLimit(2)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain)
      if let parent = TaskProjects.project(of: task, in: model.snapshot.tasks), parent.id != currentProjectID {
        Button { revealProject(parent.id) } label: {
          Label(parent.title, systemImage: "square.stack")
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Открыть проект «" + parent.title + "»")
          .contextMenu {
            Button("Изменить проект", systemImage: "pencil") {
              if let stored = model.snapshot.tasks.first(where: { $0.id == parent.id }) {
                projectEditor = TaskPresentation(taskID: parent.id, input: TaskInput(stored))
              }
            }.disabled(!model.canEdit)
          }
      }
      if showsListStatus {
        Text("Статус: " + (displayedCompleted ? "Готово" : model.snapshot.lists.first { $0.id == task.listID }?.name ?? "Входящие"))
          .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
      }
      }
      let urls = TaskLinks(stored: task.description).urls
      if let url = urls.first {
        Link(destination: url) {
          HStack(spacing: 2) {
            Image(systemName: "link").font(.system(size: 12, weight: .medium))
              .frame(width: 22, height: 22)
            if urls.count > 1 {
              Text("+\(urls.count - 1)").font(.caption2.weight(.medium)).monospacedDigit()
            }
          }.foregroundStyle(Color.accent).fixedSize().contentShape(Rectangle())
        }.buttonStyle(.plain).help(url.absoluteString)
          .accessibilityLabel("Открыть ссылку задачи")
          .accessibilityValue("Ссылок: \(urls.count)")
          .accessibilityHint(url.absoluteString)
      }
    }
      if showsCompletionDate && task.completed { CompletedTaskDateLabel(task: task) }
    }
    .padding(.horizontal, 10).padding(.vertical, 8)
    .background(mergedCard ? Color.clear : Color.taskCardSurface, in: RoundedRectangle(cornerRadius: 12))
    .overlay {
      RoundedRectangle(cornerRadius: 12).strokeBorder(
        showInspector && !restrictedMenu ? Color.accent : .clear, lineWidth: 1.5)
    }
    #if os(macOS)
      .background {
        if !isPreview {
          MacTaskInspector(model: model, task: task, centered: centeredInspector, isPresented: $showInspector).allowsHitTesting(false)
        }
      }
    #endif
    .contextMenu {
      if task.completed {
        Button("Вернуть в работу", systemImage: "arrow.uturn.backward") { model.perform(.completed(task.id, false)) }
          .disabled(!model.canEdit)
        TaskCalendarMenuItem(model: model, task: task, replan: editTask)
        Button("Удалить задачу", role: .destructive) { confirmDelete = true }.disabled(!model.canEdit)
      } else if restrictedMenu {
        Button("Запланировать заново", systemImage: "calendar.badge.clock") { editTask() }
          .disabled(!model.canEdit)
        Button("Удалить задачу", role: .destructive) { confirmDelete = true }
          .disabled(!model.canEdit)
      } else {
        Button("Удалить задачу", role: .destructive) { confirmDelete = true }.disabled(!model.canEdit)
        Menu("Добавить тег") {
          if model.snapshot.tags.isEmpty { Text("Пока нет тегов") }
          ForEach(model.snapshot.tags) { tag in
            Toggle(tag.name, isOn: Binding(
              get: { task.tagIDs.contains(tag.id) },
              set: { selected in
                guard let current = model.snapshot.tasks.first(where: { $0.id == task.id }) else { return }
                var input = TaskInput(current)
                let inherited = TaskProjects.project(of: current, in: model.snapshot.tasks)?.tagIDs ?? []
                input = TaskTagInheritance.setting(tag.id, selected: selected, input: input, inherited: inherited)
                model.perform(.task(task.id, input))
              })).disabled(TaskProjects.project(of: task, in: model.snapshot.tasks)?.tagIDs.contains(tag.id) == true)
          }
        }.disabled(!model.canEdit)
        TaskCalendarMenuItem(model: model, task: task, replan: editTask)
      if task.recurrence != nil && !task.completed {
        Button("Пропустить повторение", systemImage: "forward.end") { model.perform(.recurrenceAction(task.id, "skip")) }
          .disabled(!model.canEdit)
      }

          Button("Преобразовать в проект") { model.convertToProject(task.id) }
            .disabled(!model.canEdit || task.parentID != nil || task.recurrence != nil)
          Menu("Переместить в проект") {
            ForEach(model.projectDestinations(for: task)) { project in
              Button(project.title) { model.moveTask(task.id, intoProject: project.id) }
            }
          }.disabled(!model.canEdit || model.projectDestinations(for: task).isEmpty)
          if task.parentID != nil {
            Button("Убрать из проекта") {
              var input = TaskInput(task)
              input.parentID = nil
              model.perform(.task(task.id, input))
            }.disabled(!model.canEdit)
          }
        Menu("Переместить в список") {
          Button("Входящие") { model.move(task.id, to: nil) }
          ForEach(model.snapshot.rootLists) { list in
            Button(list.name) { model.move(task.id, to: list.id) }
          }
        }.disabled(!model.canEdit)
      }
    }
    #if os(macOS)
    .onAppear { TaskTagMenuHeight.install() }
    #endif
    .sheet(item: $projectEditor) { ProjectEditor(model: model, presentation: $0) }
    .confirmationDialog("Удалить задачу?", isPresented: $confirmDelete, titleVisibility: .visible) {
      if task.recurrence != nil {
        Button("Только это повторение", role: .destructive) { model.perform(.deleteTask(task.id)) }
        Button("Это и следующие", role: .destructive) { model.perform(.recurrenceAction(task.id, "deleteFuture")) }
      } else { Button("Удалить", role: .destructive) { model.perform(.deleteTask(task.id)) } }
      Button("Отмена", role: .cancel) {}
    }
  }
  private func editTask() {
    #if os(macOS)
    showInspector = true
    #else
    open()
    #endif
  }
}
