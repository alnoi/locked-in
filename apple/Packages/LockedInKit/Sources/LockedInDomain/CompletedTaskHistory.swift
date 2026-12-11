import Foundation

public protocol CompletedTaskHistoryRepository: Sendable {
  func completedTaskHistory(limit: Int, offset: Int) async throws -> CompletedTaskHistoryPage
}

public struct CompletedTaskHistoryPage: Sendable {
  public let items: [TaskRecord]
  public let total: Int
  public let isCached: Bool

  public init(items: [TaskRecord], total: Int, isCached: Bool = false) {
    self.items = items; self.total = total; self.isCached = isCached
  }
}

public enum CompletedTaskHistory {
  public static func page(
    tasks: [TaskRecord], limit: Int, offset: Int, isCached: Bool = false
  ) -> CompletedTaskHistoryPage {
    let completed = tasks.filter(\.completed).sorted {
      if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
      return $0.id.uuidString < $1.id.uuidString
    }
    let start = min(max(0, offset), completed.count)
    let count = min(max(0, limit), completed.count - start)
    return CompletedTaskHistoryPage(
      items: Array(completed[start..<(start + count)]), total: completed.count, isCached: isCached)
  }
}
