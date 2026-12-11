import LockedInData
import LockedInDomain
import SwiftUI

struct QuickTaskScrollTarget: Hashable {
  var listID: UUID?
  var parentID: UUID? = nil
}

struct QuickTaskCard: View {
  @Environment(\.mergedTaskCard) private var mergedCard
  @Bindable var model: AppModel
  var listID: UUID?
  var parentID: UUID? = nil
  var requiredTags: [UUID] = []
  var planForToday = false
  var reveal: () -> Void = {}
  @State private var title = ""
  @State private var tagIDs: [UUID] = []
  @State private var saving = false
  @State private var errorMessage: String?
  @State private var focused = false
  private var active: Bool { focused || !title.isEmpty || !tagIDs.isEmpty }
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 2]))
        .foregroundStyle(.secondary.opacity(0.6)).frame(width: 17, height: 17).padding(.top, 2)
      VStack(alignment: .leading, spacing: 4) {
        QuickTaskTitleInput(title: $title, focused: $focused) {
          Task { await save(draft, keepFocus: true) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel("Новая задача в списке")
        if active {
          HStack(spacing: 8) {
            Menu {
              if model.snapshot.tags.isEmpty { Text("Пока нет тегов") }
              ForEach(model.snapshot.tags) { tag in
                Toggle(
                  tag.name,
                  isOn: Binding(
                    get: { selectedTags.contains(tag.id) },
                    set: { selected in
                      if selected {
                        tagIDs.append(tag.id)
                      } else {
                        tagIDs.removeAll { $0 == tag.id }
                      }
                    })
                ).disabled(requiredTags.contains(tag.id) || inheritedTags.contains(tag.id))
              }
            } label: {
              Group {
                if selectedTags.isEmpty {
                  Text("# тег").foregroundStyle(.secondary)
                } else {
                  TaskTagStyle.label(model.snapshot.tags.filter { selectedTags.contains($0.id) })
                }
              }.font(.caption).lineLimit(2)
            }.font(.caption).menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
              .boundedTaskSelectionMenu(.tags, titles: model.snapshot.tags.map(\.name))
            Spacer(minLength: 0)
            Button {
              Task { await save(draft, keepFocus: true) }
            } label: {
              Image(systemName: saving ? "ellipsis" : "arrow.up.circle.fill").font(.title3)
            }.buttonStyle(.plain).foregroundStyle(Color.accent)
              .disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
              .accessibilityLabel("Создать задачу")
          }
        }
        EditorFooter(message: errorMessage)
      }
    }.padding(.horizontal, 10).padding(.vertical, 8).frame(minHeight: 40)
      .background(mergedCard ? Color.clear : Color.taskCardSurface, in: RoundedRectangle(cornerRadius: 12))
      .contentShape(RoundedRectangle(cornerRadius: 12))
      .onTapGesture { focused = true }
      .background {
        QuickTaskOutsideClick(enabled: active && !saving, outside: finishEditing).allowsHitTesting(
          false)
      }
      .background {
        GeometryReader { geometry in
          Color.clear.onChange(of: geometry.size.height) { _, _ in revealIfFocused() }
        }
      }
      .onChange(of: focused) { _, value in if value { revealIfFocused() } }
      .onChange(of: title.isEmpty) { _, empty in if empty { revealIfFocused() } }
      .disabled(!model.canEdit)
  }
  private func revealIfFocused() {
    guard focused else { return }
    // Wait for the growing editor and newly inserted tasks to finish layout.
    DispatchQueue.main.async { reveal() }
  }
  private var inheritedTags: [UUID] { parentID.flatMap { id in model.snapshot.projects.first { $0.id == id }?.tagIDs } ?? [] }
  private var selectedTags: Set<UUID> { Set(tagIDs).union(requiredTags).union(inheritedTags) }
  private var draft: TaskInput {
    TaskInput(
      title: title.trimmingCharacters(in: .whitespacesAndNewlines), listID: listID, parentID: parentID,
      plannedAt: planForToday ? .now : nil, tagIDs: Array(selectedTags), ownTagIDs: Array(Set(tagIDs).union(requiredTags)))
  }
  private func finishEditing() {
    guard !saving else { return }
    let input = draft
    focused = false
    if input.title.isEmpty {
      title = ""
      tagIDs = []
      errorMessage = nil
    } else {
      Task { await save(input, keepFocus: false) }
    }
  }
  @MainActor private func save(_ input: TaskInput, keepFocus: Bool) async {
    guard !saving, !input.title.isEmpty else { return }
    saving = true
    defer { saving = false }
    do {
      try await model.mutate(.task(nil, input))
      if draft.title == input.title && Set(draft.ownTagIDs ?? []) == Set(input.ownTagIDs ?? []) {
        title = ""
        tagIDs = []
      }
      errorMessage = nil
      if keepFocus { focused = true }
    } catch { errorMessage = UserFacingErrors.message(error) }
  }
}
