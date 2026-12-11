import Foundation
import LockedInData
import LockedInDomain

extension AppModel {
  static let completedHistoryPageSize = 25

  func completedTaskHistoryPage(page: Int, search: String) async throws -> CompletedTaskHistoryPage {
    let (offset, overflow) = (max(1, page) - 1).multipliedReportingOverflow(by: Self.completedHistoryPageSize)
    guard !overflow else { throw TrackerError.validation("Некорректная страница истории.") }
    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
    if !query.isEmpty {
      let matching = snapshot.tasks.filter {
        $0.title.localizedCaseInsensitiveContains(query)
          || ($0.description?.localizedCaseInsensitiveContains(query) ?? false)
      }
      return CompletedTaskHistory.page(tasks: matching, limit: Self.completedHistoryPageSize,
        offset: offset, isCached: settings.mode == .server && isOffline)
    }
    guard let source = repository as? any CompletedTaskHistoryRepository else {
      return CompletedTaskHistory.page(tasks: snapshot.tasks, limit: Self.completedHistoryPageSize,
        offset: offset, isCached: settings.mode == .server)
    }
    let identity = settings.identity
    let userID = snapshot.user.id
    let revision = mutationRevision
    do {
      let result = try await source.completedTaskHistory(limit: Self.completedHistoryPageSize, offset: offset)
      try Task.checkCancellation()
      guard identity == settings.identity, userID == snapshot.user.id,
        revision == mutationRevision, !isMutating, !needsAuthentication else { throw CancellationError() }
      if let offline = source as? OfflineTaskRepository, let cached = try await offline.restore() {
        try Task.checkCancellation()
        guard identity == settings.identity, userID == snapshot.user.id, cached.user.id == userID,
          revision == mutationRevision, !isMutating, !needsAuthentication else { throw CancellationError() }
        if snapshot.tasks != cached.tasks { snapshot.tasks = cached.tasks }
      }
      return result
    } catch {
      guard identity == settings.identity, userID == snapshot.user.id else { throw CancellationError() }
      if !Task.isCancelled, (error as? AuthenticationError) == .sessionExpired { await requireAuthentication(error) }
      throw error
    }
  }
}
