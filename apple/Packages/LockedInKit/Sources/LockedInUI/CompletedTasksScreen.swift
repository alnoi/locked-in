import LockedInData
import LockedInDomain
import SwiftUI

struct CompletedTasksScreen: View {
  @Bindable var model: AppModel
  var search: String
  var open: (TaskRecord) -> Void
  var create: () -> Void

  @State private var page = 1
  @State private var items: [TaskRecord] = []
  @State private var total = 0
  @State private var loading = false
  @State private var errorMessage: String?
  @State private var connectionFailure = false
  @State private var cached = false
  @State private var loadedQuery: Query?
  @State private var totalFilter: Filter?
  @State private var activeFetchID: UUID?
  @State private var reloadRevision = 0
  @State private var taskDragSession = BoardReorderSession(kind: .task)

  private struct Filter: Hashable {
    var identity: String
    var userID: UUID
    var search: String
  }
  private struct Query: Hashable {
    var filter: Filter
    var page: Int
  }
  private struct Request: Equatable {
    var query: Query
    var mutationRevision: Int
    var isMutating: Bool
    var lastRefresh: Date?
    var isOffline: Bool
    var hasLoaded: Bool
    var needsAuthentication: Bool
    var reloadRevision: Int
  }

  private var filter: Filter {
    Filter(identity: model.settings.identity, userID: model.snapshot.user.id, search: search)
  }
  private var query: Query { Query(filter: filter, page: page) }
  private var request: Request {
    Request(query: query, mutationRevision: model.mutationRevision, isMutating: model.isMutating,
      lastRefresh: model.lastRefresh, isOffline: model.isOffline, hasLoaded: model.hasLoaded,
      needsAuthentication: model.needsAuthentication, reloadRevision: reloadRevision)
  }
  private var currentItems: [TaskRecord] { loadedQuery == query ? items : [] }
  private var knownTotal: Int { totalFilter == filter ? total : 0 }
  private var pageCount: Int { Self.pages(for: knownTotal) }
  private var isSearching: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  private var canTurnPage: Bool { !loading && loadedQuery == query && !model.isMutating }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      if let errorMessage {
        if currentItems.isEmpty {
          errorState(errorMessage)
        } else {
          HStack(spacing: 10) {
            Image(systemName: connectionFailure ? "wifi.slash" : "exclamationmark.circle")
            Text(errorMessage).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
            Button("Повторить", action: retry).buttonStyle(.bordered).disabled(loading)
          }.foregroundStyle(.secondary).padding(.horizontal, 24).padding(.bottom, 12)
          taskList
        }
      } else if loadedQuery != query {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if currentItems.isEmpty {
        EmptyState(symbol: isSearching ? "magnifyingglass" : "checkmark.circle",
          title: isSearching ? "Ничего не найдено" : "Пока нет завершённых задач",
          message: isSearching ? "Попробуй другое название или очисти поиск."
            : "Выполненные задачи появятся здесь. Сначала — самые новые.", action: nil)
      } else {
        taskList
      }
      Divider()
      pagination
    }
    .task(id: request) { await load(request) }
    .onChange(of: filter) { _, _ in resetFilter() }
    .onDisappear { taskDragSession.reset() }
  }

  private var header: some View {
    HStack {
      VStack(alignment: .leading, spacing: 5) {
        Text("Завершённые задачи. Сначала самые новые.")
          .font(.subheadline).foregroundStyle(.secondary)
        Text(totalFilter == filter ? "\(knownTotal) задач" : "История задач")
          .font(.largeTitle.bold())
      }
      Spacer()
      Button(action: create) { Label("Добавить", systemImage: "plus") }
        .buttonStyle(.borderedProminent).disabled(!model.canEdit)
    }.padding(24)
  }

  private var taskList: some View {
    Group {
      #if os(iOS)
      ScrollView {
        LazyVStack(spacing: 6) { taskCards }
          .padding(.horizontal, 16).padding(.vertical, 8)
      }.refreshable { await refresh() }
      #else
      List {
        taskCards.listRowSeparator(.hidden).listRowBackground(Color.clear)
      }.listStyle(.plain).refreshable { await refresh() }
      #endif
    }
    // Recreate only when changing pages or filters; refreshes retain position and cards.
    .id(query)
  }

  private var taskCards: some View {
    TaskReorderGroup(model: model, tasks: currentItems, session: taskDragSession, open: open,
      reorderEnabled: false, newestCompletedFirst: true, showsCompletionDates: true)
  }

  private var pagination: some View {
    HStack(spacing: 12) {
      Button("Назад") { go(to: page - 1) }
        .disabled(!canTurnPage || page <= 1)
      VStack(spacing: 3) {
        Text("Страница \(page) из \(pageCount)").font(.caption).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.7)
        if cached && loadedQuery == query {
          Label("Локальная копия", systemImage: "internaldrive")
            .font(.caption2).foregroundStyle(.secondary)
        }
      }
      .overlay(alignment: .trailing) {
        if loading && loadedQuery == query {
          ProgressView().controlSize(.mini).offset(x: 18)
        }
      }
      Button("Вперёд") { go(to: page + 1) }
        .disabled(!canTurnPage || page >= pageCount)
    }.buttonStyle(.bordered).frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 14)
  }

  private func errorState(_ message: String) -> some View {
    VStack(spacing: 12) {
      EmptyState(symbol: connectionFailure ? "wifi.slash" : "exclamationmark.circle",
        title: connectionFailure ? "Нет связи с сервером" : "Не удалось загрузить историю",
        message: connectionFailure ? "Проверь подключение и попробуй ещё раз." : message,
        action: nil)
      Button("Повторить", action: retry).buttonStyle(.bordered).disabled(loading)
        .padding(.bottom, 30)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func resetFilter() {
    page = 1
    items = []; total = 0; loadedQuery = nil; totalFilter = nil
    cached = false; errorMessage = nil; connectionFailure = false
    reloadRevision += 1
  }

  private func go(to newPage: Int) {
    guard canTurnPage, (1...pageCount).contains(newPage) else { return }
    items = []; loadedQuery = nil; cached = false; errorMessage = nil
    page = newPage
  }

  private func retry() {
    errorMessage = nil; connectionFailure = false
    reloadRevision += 1
  }

  private func refresh() async {
    await model.refresh()
    reloadRevision += 1
  }

  private func load(_ expected: Request) async {
    guard !Task.isCancelled, expected == request else { return }
    guard expected.hasLoaded, !expected.needsAuthentication else {
      activeFetchID = nil; loading = false
      items = []; total = 0; loadedQuery = nil; totalFilter = nil; cached = false
      return
    }
    guard !expected.isMutating else {
      activeFetchID = nil; loading = false
      return
    }
    let fetchID = UUID()
    activeFetchID = fetchID
    loading = true; errorMessage = nil; connectionFailure = false
    defer {
      if activeFetchID == fetchID { loading = false; activeFetchID = nil }
    }
    do {
      let result = try await model.completedTaskHistoryPage(page: expected.query.page,
        search: expected.query.filter.search)
      guard !Task.isCancelled, activeFetchID == fetchID, expected == request else { return }
      total = max(0, result.total)
      totalFilter = expected.query.filter
      let lastPage = Self.pages(for: total)
      if page > lastPage {
        items = []; loadedQuery = nil; cached = false
        page = lastPage
        return
      }
      items = result.items; cached = result.isCached; loadedQuery = expected.query
    } catch {
      guard !Task.isCancelled, !(error is CancellationError), activeFetchID == fetchID,
        expected == request else { return }
      connectionFailure = UserFacingErrors.isConnectionFailure(error)
      errorMessage = connectionFailure ? "Нет связи с сервером" : model.friendly(error)
    }
  }

  private static func pages(for total: Int) -> Int {
    total > 0 ? (total - 1) / AppModel.completedHistoryPageSize + 1 : 1
  }
}
