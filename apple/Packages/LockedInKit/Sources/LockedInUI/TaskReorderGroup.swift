import LockedInDomain
import SwiftUI
import UniformTypeIdentifiers

struct TaskReorderGroup: View {
  @Bindable var model: AppModel
  var tasks: [TaskRecord]
  var session: BoardReorderSession
  var open: (TaskRecord) -> Void
  var listDrop: BoardDropDelegate? = nil
  var reorderEnabled = true
  var restrictedMenu = false
  var newestCompletedFirst = false
  var showsCompletionDates = false
  var destinationListID: UUID? = nil
  private var previewTasks: [TaskRecord] {
    var result = tasks
    if let source = session.source, let placement = session.placement,
      var moving = model.snapshot.tasks.first(where: { $0.id == source }) {
      result.removeAll { $0.id == source }
      moving.parentID = placement.parentID
      moving.listID = placement.listID
      if placement.listID == destinationListID || listDrop == nil { result.append(moving) }
    }
    return ordered(result)
  }
  private func ordered(_ records: [TaskRecord]) -> [TaskRecord] {
    if newestCompletedFirst {
      return records.sorted {
        if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
        return $0.id.uuidString < $1.id.uuidString
      }
    }
    guard session.source != nil else { return model.orderedTasks(records) }
    let positions = Dictionary(uniqueKeysWithValues: session.order.enumerated().map { ($0.element, $0.offset) })
    return model.orderedTasks(records).sorted { positions[$0.id, default: Int.max] < positions[$1.id, default: Int.max] }
  }
  private var ids: [UUID] { previewTasks.map(\.id) }
  private func begin(_ id: UUID) -> NSItemProvider {
    session.begin(id, order: model.orderedTasks(model.snapshot.tasks).map(\.id))
  }
  var body: some View {
    ForEach(previewTasks) { task in
      Group {
        card(for: task)
      }
        .transition(.asymmetric(insertion: .opacity,
          removal: .scale(scale: 0.88).combined(with: .opacity)))
        .contentShape(Rectangle())
        .modifier(ReorderDragSource(id: task.id, provider: { begin(task.id) },
          enabled: reorderEnabled && !task.completed,
          preview: AnyView(TaskReorderPreview(model: model, task: task))))
        .modifier(ReorderSourceAppearance(active: session.source == task.id))
        .modifier(TaskPlacementTarget(model: model, target: task,
          projectHeader: TaskProjects.isProject(task, in: model.snapshot.tasks),
          session: session, listDrop: listDrop, enabled: reorderEnabled && !task.completed))
    }
    .animation(.snappy(duration: 0.12, extraBounce: 0), value: ids)
  }
  @ViewBuilder private func card(for task: TaskRecord) -> some View {
    if let project = model.snapshot.projects.first(where: { $0.id == task.id }) {
      ProjectCardHeader(model: model, project: project, showsCompletionDate: showsCompletionDates)
    } else {
      TaskRow(model: model, task: task, open: { open(task) }, restrictedMenu: restrictedMenu, showsCompletionDate: showsCompletionDates)
    }
  }
}
