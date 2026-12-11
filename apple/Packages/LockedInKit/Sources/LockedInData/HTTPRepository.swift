import Foundation
import LockedInDomain

public struct HTTPRepository: TaskSyncRemote, TaskOrderRepository, CompletedTaskHistoryRepository {
  public let baseURL: URL
  private let accessToken: String?
  private let session: URLSession
  public init(baseURL: URL, session: URLSession = .shared, accessToken: String? = nil) {
    self.baseURL = baseURL
    self.session = session
    self.accessToken = accessToken
  }
  private struct Collection<Value: Decodable>: Decodable {
    let items: [Value]
    let total: Int
  }
  public func load() async throws -> Snapshot {
    async let order: TaskOrder = request("task-order")
    async let user: UserRecord = request("me")
    async let tasks: Collection<TaskRecord> = request("tasks")
    async let boards: Collection<BoardRecord> = request("boards")
    async let lists: Collection<TaskList> = request("lists")
    async let tags: Collection<TagRecord> = request("tags")
    async let comments: Collection<CommentRecord> = request("comments")
    async let calendarBlocks: Collection<CalendarBlockRecord> = request("calendar-blocks")
    return try await Snapshot(
      user: user, tasks: tasks.items, boards: boards.items, lists: lists.items, tags: tags.items,
      comments: comments.items, taskOrder: order, calendarBlocks: calendarBlocks.items)
  }
  public func completedTaskHistory(limit: Int, offset: Int) async throws -> CompletedTaskHistoryPage {
    guard (1...200).contains(limit), offset >= 0 else { throw RequestFailure.invalidRequest }
    let tasks: Collection<TaskRecord> = try await request("tasks", queryItems: [
      URLQueryItem(name: "completed", value: "true"),
      URLQueryItem(name: "limit", value: String(limit)),
      URLQueryItem(name: "offset", value: String(offset)),
      URLQueryItem(name: "sortBy", value: "updatedAt"),
      URLQueryItem(name: "sortDesc", value: "1"),
    ])
    return CompletedTaskHistoryPage(items: Array(tasks.items.prefix(limit)), total: tasks.total)
  }
  public func saveTaskOrder(_ ids: [UUID], initializeOnly: Bool) async throws -> TaskOrder {
    try await request("task-order", method: "PUT", body: ["taskIDs": ids.map(\.uuidString), "initializeOnly": initializeOnly])
  }
  public func createTask(id: UUID, input: TaskInput) async throws -> TaskRecord {
    var body = try object(input)
    body["id"] = id.uuidString
    return try await request("tasks", method: "POST", body: body)
  }
  public func apply(_ change: Change) async throws -> ChangeResult {
    switch change {
    case .restore(let record):
      switch record {
      case .task(let value): return .task(try await request("tasks/\(value.id.uuidString)/restore", method: "POST"))
      case .calendarBlock(let value): return .calendarBlock(try await request("calendar-blocks/\(value.id.uuidString)/restore", method: "POST"))
      case .board(let value): return .board(try await request("boards/\(value.id.uuidString)/restore", method: "POST"))
      case .list(let value): return .list(try await request("lists/\(value.id.uuidString)/restore", method: "POST"))
      case .tag(let value): return .tag(try await request("tags/\(value.id.uuidString)/restore", method: "POST"))
      case .comment(let value): return .comment(try await request("comments/\(value.id.uuidString)/restore", method: "POST"))
      case .deleted: throw TrackerError.validation("Невозможно восстановить удаление без записи.")
      }
    case .task(let id, let input):
      var body = try object(input)
      if id != nil {
        for key in [
          "description", "listID", "parentID", "deadlineDate", "deadlineAt", "plannedDate", "plannedAt",
          "durationMinutes",
        ] where body[key] == nil {
          body["clear" + key.prefix(1).uppercased() + key.dropFirst()] = true
        }
      }
      return .task(
        try await request(path("tasks", id), method: id == nil ? "POST" : "PATCH", body: body))
    case .completed(let id, let completed, let completedAt):
      return .task(
        try await request(
          "tasks/\(id.uuidString)/\(completed ? "complete" : "reopen")", method: "POST",
          body: completed ? try object(TaskCompletionPayload(completedAt: completedAt ?? .now)) : nil))
    case .calendarBlock(let id, let input):
      try CalendarBlocks.validate(input)
      var body = try object(input)
      if id == nil { body["id"] = (input.id ?? UUID()).uuidString } else { body.removeValue(forKey: "id") }
      return .calendarBlock(try await request(path("calendar-blocks", id), method: id == nil ? "POST" : "PATCH", body: body))
    case .calendarBlockOccurrence(let id, let date, let startsAt, let duration):
      guard TaskPlanning.date(date) != nil, (1...1440).contains(duration) else { throw TrackerError.validation("Проверь дату и длительность блока.") }
      let body = try object(CalendarBlockOccurrencePayload(startsAt: startsAt, durationMinutes: duration))
      return .calendarBlock(try await request("calendar-blocks/\(id.uuidString)/occurrences/\(date)", method: "PUT", body: body))
    case .resetCalendarBlockOccurrence(let id, let date):
      guard TaskPlanning.date(date) != nil else { throw TrackerError.validation("Некорректная дата блока.") }
      return .calendarBlock(try await request("calendar-blocks/\(id.uuidString)/occurrences/\(date)", method: "DELETE"))
    case .board(let id, let input):
      var body = try object(input)
      if id != nil {
        if input.parentID == nil { body["clearParentID"] = true }
        if input.filterCompleted == nil { body["clearFilterCompleted"] = true }
      }
      return .board(
        try await request(path("boards", id), method: id == nil ? "POST" : "PATCH", body: body))
    case .list(let id, let input):
      return .list(
        try await request(
          path("lists", id), method: id == nil ? "POST" : "PATCH", body: try object(input)))
    case .tag(let id, let name, let color):
      return .tag(
        try await request(
          path("tags", id), method: id == nil ? "POST" : "PATCH",
          body: ["name": name, "color": color]))
    case .comment(let id, let taskID, let text, let images):
      var body: [String: Any] = ["text": text]
      if id == nil { body["taskID"] = taskID.uuidString }
      if let images {
        body["images"] = images.map { image -> [String: Any] in
          var value: [String: Any] = ["id": image.id.uuidString]
          if let data = image.data {
            value["contentType"] = image.contentType; value["fileName"] = image.fileName
            value["data"] = data.base64EncodedString()
          }
          return value
        }
      }
      return .comment(
        try await request(path("comments", id), method: id == nil ? "POST" : "PATCH", body: body))
    case .recurrenceAction(let id, let action, let at):
      var body: [String: Any] = ["action": action]
      if action == "skip" { body.merge(try object(TaskCompletionPayload(completedAt: at ?? .now))) { _, new in new } }
      let task: TaskRecord = try await request("tasks/\(id.uuidString)/recurrence-action", method: "POST", body: body)
      return action == "deleteFuture" ? .deleted(.task, id) : .task(task)
    case .deleteTask(let id):
      try await remove("tasks", id)
      return .deleted(.task, id)
    case .deleteCalendarBlock(let id):
      try await remove("calendar-blocks", id)
      return .deleted(.calendarBlock, id)
    case .deleteBoard(let id):
      try await remove("boards", id)
      return .deleted(.board, id)
    case .deleteList(let id):
      try await remove("lists", id)
      return .deleted(.list, id)
    case .deleteTag(let id):
      try await remove("tags", id)
      return .deleted(.tag, id)
    case .deleteComment(let id):
      try await remove("comments", id)
      return .deleted(.comment, id)
    }
  }
  public func commentImage(commentID: UUID, imageID: UUID) async throws -> Data {
    let data = try await send("comments/\(commentID.uuidString)/images/\(imageID.uuidString)", method: "GET")
    guard data.count <= NoteAttachmentRules.maxStoredBytes else { throw RequestFailure.invalidAttachment }
    return data
  }
  private func path(_ resource: String, _ id: UUID?) -> String {
    id.map { resource + "/" + $0.uuidString } ?? resource
  }
  public func integrationTokenStatus() async throws -> IntegrationTokenStatus {
    try await request("me/integration-token")
  }
  public func rotateIntegrationToken() async throws -> IssuedIntegrationToken {
    try await request("me/integration-token", method: "POST")
  }
  public func revokeIntegrationToken() async throws {
    _ = try await send("me/integration-token", method: "DELETE")
  }
  private func object<T: Encodable>(_ value: T) throws -> [String: Any] {
    guard let object = try JSONSerialization.jsonObject(with: JSONCodec.encoder().encode(value)) as? [String: Any] else {
      throw RequestFailure.internalError
    }
    return object
  }
  private func request<T: Decodable>(
    _ path: String, method: String = "GET", body: [String: Any]? = nil, queryItems: [URLQueryItem] = []
  ) async throws
    -> T
  {
    let data = try await send(path, method: method, body: body, queryItems: queryItems)
    return try JSONCodec.decoder().decode(T.self, from: data)
  }
  private func remove(_ resource: String, _ id: UUID) async throws {
    _ = try await send(path(resource, id), method: "DELETE")
  }
  private func send(
    _ path: String, method: String, body: [String: Any]? = nil, queryItems: [URLQueryItem] = []
  ) async throws -> Data {
    guard var components = URLComponents(
      url: baseURL.appendingPathComponent("api/v1/" + path), resolvingAgainstBaseURL: false
    ) else { throw URLError(.badURL) }
    if !queryItems.isEmpty { components.queryItems = (components.queryItems ?? []) + queryItems }
    guard let url = components.url else { throw URLError(.badURL) }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.cachePolicy = .reloadIgnoringLocalCacheData
    if let accessToken { request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization") }
    request.timeoutInterval = 12
    if let body {
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    let (data, response) = try await session.data(for: request)
    guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    guard (200..<300).contains(response.statusCode) else {
      throw ServerFailureMapper.error(status: response.statusCode, data: data, operation: .tracker)
    }
    return data
  }
}

private struct TaskCompletionPayload: Encodable { let completedAt: Date }

private struct CalendarBlockOccurrencePayload: Encodable { let startsAt: Date; let durationMinutes: Int }
