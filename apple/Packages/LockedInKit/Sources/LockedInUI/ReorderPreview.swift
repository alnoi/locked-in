import LockedInDomain
import SwiftUI

private struct ReorderPreviewKey: EnvironmentKey {
  static let defaultValue = false
}
extension EnvironmentValues {
  var isReorderPreview: Bool {
    get { self[ReorderPreviewKey.self] }
    set { self[ReorderPreviewKey.self] = newValue }
  }
}

// A separate layout of the object, independent of the window's clipped viewport.
// This canvas is rendered once at drag start; it never includes screen overlays.
struct ReorderPreviewCanvas: View {
  var content: AnyView
  var size: CGSize
  var body: some View {
    ViewThatFits(in: .vertical) {
      content.fixedSize(horizontal: false, vertical: true)
      content.fixedSize(horizontal: false, vertical: true)
        .frame(height: size.height, alignment: .top)
        .clipped()
        .mask {
          VStack(spacing: 0) {
            Color.white
            LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom)
              .frame(height: min(64, size.height * 0.2))
          }
        }
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .clipped()
    .allowsHitTesting(false)
    .environment(\.isReorderPreview, true)
    .transaction { $0.disablesAnimations = true }
  }
}

// A column/row preview uses the existing task component without scroll views,
// quick-entry editors, drag handlers, or other controls that can affect app state.
struct ListReorderPreview: View {
  @Bindable var model: AppModel
  var title: String
  var symbol: String
  var tasks: [TaskRecord]
  var columns: Bool
  var hasActions = true
  private var previewTasks: [TaskRecord] { Array(model.orderedTasks(tasks).prefix(18)) }
  var body: some View {
    VStack(alignment: .leading, spacing: columns ? 10 : 6) {
      HStack {
        if !columns { Image(systemName: symbol).foregroundStyle(Color.accent) }
        Text(title).font(columns ? .title3.bold() : .headline).lineLimit(1)
        Text("\(tasks.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        if hasActions { Image(systemName: "ellipsis").frame(width: 24, height: 24) }
        Image(systemName: "plus")
      }.padding(.horizontal, columns ? 4 : 0)
      VStack(spacing: 6) {
        ForEach(previewTasks) { task in
          TaskReorderPreview(model: model, task: task)
        }
        HStack {
          Circle().stroke(style: StrokeStyle(lineWidth: 1.5, dash: [1, 2]))
            .foregroundStyle(.secondary.opacity(0.6)).frame(width: 17, height: 17)
          Spacer()
        }.padding(10).frame(minHeight: 34)
          .background(Color.taskCardSurface, in: RoundedRectangle(cornerRadius: 12))
      }.padding(columns ? 2 : 0)
    }
    .padding(.horizontal, columns ? 6 : 16)
    .padding(.vertical, columns ? 10 : 6)
  }
}

struct TaskReorderPreview: View {
  @Bindable var model: AppModel
  var task: TaskRecord
  var body: some View {
    TaskRow(model: model, task: task, open: {})
      .environment(\.mergedTaskCard, false)
  }
}

struct SidebarBoardReorderPreview: View {
  var name: String
  var symbol: String
  var count: Int
  var depth: Int
  var hasChildren: Bool
  var expanded: Bool
  var body: some View {
    HStack(spacing: 6) {
      if hasChildren {
        Image(systemName: "chevron.right")
          .font(.system(size: 10, weight: .semibold))
          .rotationEffect(.degrees(expanded ? 90 : 0))
          .frame(width: 18, height: 24)
      } else {
        Color.clear.frame(width: 18, height: 1)
      }
      HStack(spacing: 9) {
        Image(systemName: symbol).foregroundStyle(Color.accent)
        Text(name).lineLimit(1)
        Spacer(minLength: 2)
        Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.leading, CGFloat(depth) * 14)
    .padding(.vertical, 4)
  }
}
