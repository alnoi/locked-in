import LockedInDomain
import SwiftUI

private struct OpenProjectKey: EnvironmentKey {
  static let defaultValue: (UUID) -> Void = { _ in }
}
private struct RevealProjectKey: EnvironmentKey {
  static let defaultValue: (UUID) -> Void = { _ in }
}
struct ProjectFocus: Equatable {
  let id = UUID()
  var projectID: UUID
}
private struct CurrentProjectKey: EnvironmentKey {
  static let defaultValue: UUID? = nil
}
extension EnvironmentValues {
  var openProject: (UUID) -> Void {
    get { self[OpenProjectKey.self] }
    set { self[OpenProjectKey.self] = newValue }
  }
  var revealProject: (UUID) -> Void {
    get { self[RevealProjectKey.self] }
    set { self[RevealProjectKey.self] = newValue }
  }
  var currentProjectID: UUID? {
    get { self[CurrentProjectKey.self] }
    set { self[CurrentProjectKey.self] = newValue }
  }
}

struct ProjectProgress: View {
  @Bindable var model: AppModel
  var project: ProjectRecord
  private var children: [TaskRecord] { model.snapshot.currentTasks.filter { $0.parentID == project.id } }
  var body: some View {
    Label("\(children.filter(\.completed).count) из \(children.count) задач", systemImage: "square.stack")
      .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
  }
}

struct ProjectCardHeader: View {
  @Bindable var model: AppModel
  var project: ProjectRecord
  var showsCompletionDate = false
  @Environment(\.openProject) private var openProject
  @Environment(\.mergedTaskCard) private var mergedCard
  @State private var editor: TaskPresentation?
  @State private var child: TaskPresentation?
  @State private var confirmDelete = false
  var body: some View {
    VStack(alignment: .trailing, spacing: 4) {
    HStack(alignment: .top, spacing: 8) {
      Button { openProject(project.id) } label: {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(project.title).font(.body.weight(.semibold)).strikethrough(project.completed)
              .foregroundStyle(project.completed ? .secondary : .primary)
            PendingSyncBadge(pending: model.visibleUnsyncedTaskIDs.contains(project.id))
          }
          ProjectProgress(model: model, project: project)
          if let date = project.deadlineAt ?? project.deadlineDate.flatMap(DateOnly.parse) {
            Label(date.formatted(project.deadlineAt == nil ? .dateTime.day().month() : .dateTime.day().month().hour().minute()),
              systemImage: "calendar")
              .font(.caption).foregroundStyle(projectDeadlinePassed ? Color.red : Color.secondary)
          }
          let noteCount = model.snapshot.comments.filter { $0.taskID == project.id }.count
          if noteCount > 0 {
            Label("Заметки: \(noteCount)", systemImage: "note.text").font(.caption2).foregroundStyle(.secondary)
          }
          if !project.tagIDs.isEmpty {
            TaskTagStyle.label(model.snapshot.tags.filter { project.tagIDs.contains($0.id) })
              .font(.caption).lineLimit(2)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain)
      let urls = TaskLinks(stored: project.description).urls
      if let url = urls.first {
        Link(destination: url) {
          HStack(spacing: 2) {
            Image(systemName: "link")
            if urls.count > 1 { Text("+\(urls.count - 1)").font(.caption2) }
          }.font(.caption).foregroundStyle(Color.accent).frame(minWidth: 24, minHeight: 24)
        }.buttonStyle(.plain).help(url.absoluteString).accessibilityLabel("Открыть ссылку проекта")
      }
      Menu { actions } label: {
        Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Действия с проектом «" + project.title + "»")
    }
      if showsCompletionDate && project.completed,
        let task = model.snapshot.tasks.first(where: { $0.id == project.id }) {
        CompletedTaskDateLabel(task: task)
      }
    }
    .padding(.horizontal, 12).padding(.vertical, 10)
    .background(mergedCard ? Color.clear : Color.taskCardSurface, in: RoundedRectangle(cornerRadius: 12))
    .contextMenu { actions }
    .sheet(item: $editor) { ProjectEditor(model: model, presentation: $0) }
    .sheet(item: $child) { TaskEditor(model: model, presentation: $0) }
    .confirmationDialog("Удалить проект со всеми задачами?", isPresented: $confirmDelete, titleVisibility: .visible) {
      Button("Удалить", role: .destructive) {
        Task {
          do { try await model.deleteProjectAndWait(project.id) }
          catch { model.errorMessage = model.friendly(error) }
        }
      }
      Button("Отмена", role: .cancel) {}
    }
  }
  private var projectDeadlinePassed: Bool {
    guard !project.completed else { return false }
    if let date = project.deadlineAt { return date < .now }
    return project.deadlineDate.map { $0 < DateOnly.string(.now) } ?? false
  }
  @ViewBuilder private var actions: some View {
    if !project.completed {
    Button("Добавить новую задачу", systemImage: "plus") {
      child = TaskPresentation(input: TaskInput(parentID: project.id))
    }.disabled(!model.canEdit)
    Button("Изменить проект", systemImage: "pencil") {
      if let stored = model.snapshot.tasks.first(where: { $0.id == project.id }) {
        editor = TaskPresentation(taskID: project.id, input: TaskInput(stored))
      }
    }.disabled(!model.canEdit)
    }
    Button(project.completed ? "Вернуть в работу" : "Завершить проект",
      systemImage: project.completed ? "arrow.uturn.backward" : "checkmark") {
      model.perform(.completed(project.id, !project.completed))
    }.disabled(!model.canEdit)
    if !project.completed {
      Button("Расформировать проект") { model.dissolveProject(project.id) }.disabled(!model.canEdit)
    }
    Button("Удалить проект", role: .destructive) { confirmDelete = true }.disabled(!model.canEdit)
  }
}

struct ProjectsScreen: View {
  @Bindable var model: AppModel
  var search: String
  var focus: ProjectFocus? = nil
  @State private var highlightedProjectID: UUID?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var openTask: (TaskRecord) -> Void
  var create: () -> Void
  private var projects: [ProjectRecord] {
    model.orderedProjects.filter { candidate in
      !candidate.completed && (search.isEmpty || candidate.title.localizedCaseInsensitiveContains(search)
        || model.snapshot.actionableTasks.contains { child in
          child.parentID == candidate.id && child.title.localizedCaseInsensitiveContains(search)
        })
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 5) {
          Text("Проекты").font(.title2.bold())
          Text("\(projects.count) в работе")
            .font(.subheadline).foregroundStyle(.secondary)
        }
        Spacer()
        Button(action: create) { Label("Новый проект", systemImage: "plus") }
          .buttonStyle(.borderedProminent).disabled(!model.canEdit)
      }.padding(20)
      if projects.isEmpty {
        EmptyState(symbol: "square.stack", title: search.isEmpty ? "Большие планы начинаются здесь" : "Ничего не найдено",
          message: search.isEmpty ? "Собери связанные задачи в проект. Каждая может оставаться в своём списке." : "Попробуй другое название.",
          action: search.isEmpty ? create : nil)
      } else {
        ScrollViewReader { proxy in
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 380), spacing: 12, alignment: .top)],
            alignment: .leading, spacing: 12) {
            ForEach(projects) { project in
              ProjectOverviewCard(model: model, project: project, openTask: openTask)
                .id(project.id)
                .overlay {
                  RoundedRectangle(cornerRadius: 12)
                    .fill(Color.accent.opacity(highlightedProjectID == project.id ? 0.08 : 0))
                    .overlay {
                      RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accent.opacity(highlightedProjectID == project.id ? 0.85 : 0), lineWidth: 1.5)
                    }.allowsHitTesting(false)
                }
            }
          }.padding(.horizontal, 20).padding(.bottom, 20)
        }.refreshable { await model.refresh() }
        .task(id: focus?.id) {
          highlightedProjectID = nil
          guard let focus, projects.contains(where: { $0.id == focus.projectID }) else { return }
          await Task.yield()
          guard !Task.isCancelled else { return }
          withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            proxy.scrollTo(focus.projectID, anchor: .center)
          }
          if !reduceMotion {
            do { try await Task.sleep(for: .milliseconds(240)) } catch { return }
          }
          withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
            highlightedProjectID = focus.projectID
          }
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
          withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
            highlightedProjectID = nil
          }
        }
        }
      }
    }
  }
}

private struct ProjectOverviewCard: View {
  @Bindable var model: AppModel
  var project: ProjectRecord
  var openTask: (TaskRecord) -> Void
  @Environment(\.openProject) private var openProject
  private var children: [TaskRecord] {
    model.orderedTasks(model.snapshot.currentTasks.filter { $0.parentID == project.id })
  }
  var body: some View {
    VStack(spacing: 0) {
      ProjectCardHeader(model: model, project: project)
      ForEach(Array(children.prefix(4))) { child in
        Divider().padding(.leading, 35).padding(.trailing, 10)
        TaskRow(model: model, task: child, open: { openTask(child) }, showsListStatus: true)
          .padding(.leading, 16)
      }
      if children.count > 4 {
        Button { openProject(project.id) } label: {
          HStack {
            Text("Ещё \(children.count - 4) задач")
            Spacer()
            Image(systemName: "arrow.up.right")
          }.font(.caption).foregroundStyle(.secondary).padding(12).contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
      if !project.completed {
        Divider().padding(.leading, 35).padding(.trailing, 10)
        QuickTaskCard(model: model, listID: nil, parentID: project.id)
          .padding(.leading, 16).padding(.trailing, 8).padding(.bottom, 8).padding(.top, 6)
      }
    }
    .environment(\.mergedTaskCard, true)
    .environment(\.currentProjectID, project.id)
    .background(Color.taskCardSurface, in: RoundedRectangle(cornerRadius: 12))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .frame(maxWidth: .infinity, alignment: .topLeading)
  }
}
