import Foundation

public struct TaskRecord: Codable, Identifiable, Hashable, Sendable {
  public var recurrence: TaskRecurrence?
  public var id: UUID
  public var title: String
  public var description: String?
  public var listID: UUID?
  public var parentID: UUID?
  public var isProject: Bool?
  public var deadlineDate: String?
  public var deadlineAt: Date?
  public var plannedDate: String?
  public var plannedAt: Date?
  public var durationMinutes: Int?
  public var reminderMode: ReminderMode?
  public var reminderMinutesBefore: Int?
  public var completed: Bool
  public var completedAt: Date?
  public var tagIDs: [UUID]
  public var ownTagIDs: [UUID]?
  public var createdAt: Date
  public var updatedAt: Date

  public init(id: UUID = UUID(), input: TaskInput, completed: Bool = false, createdAt: Date = .now,
    completedAt: Date? = nil)
  {
    self.id = id
    title = input.title
    description = input.description
    listID = input.listID
    parentID = input.parentID
    isProject = input.isProject
    deadlineDate = input.deadlineDate
    deadlineAt = input.deadlineAt
    plannedDate = input.plannedDate
    plannedAt = input.plannedAt
    durationMinutes = input.durationMinutes
    reminderMode = input.reminderMode
    reminderMinutesBefore = input.reminderMinutesBefore
    self.completed = completed
    self.completedAt = completed ? completedAt : nil
    tagIDs = input.tagIDs
    ownTagIDs = input.ownTagIDs ?? (input.parentID == nil ? input.tagIDs : nil)
    self.createdAt = createdAt
    updatedAt = .now
  }
  public mutating func setCompleted(_ value: Bool, at: Date = .now) {
    // Repeated completion keeps the original event, including unknown dates in old archives.
    let completionTime = value ? (completed ? completedAt ?? recurrence?.completedAt : at) : nil
    completed = value
    completedAt = completionTime
    updatedAt = at
    recurrence?.completedAt = completionTime
    if value { recurrence?.skipped = false }
  }
  public var plannedEnd: Date? {
    plannedAt.map { $0.addingTimeInterval(Double(durationMinutes ?? 0) * 60) }
  }
}

public struct TaskInput: Codable, Hashable, Sendable {
  public var recurrence: RecurrenceRule?
  public var clearRecurrence: Bool?
  public var recurrenceScope: String?
  public var inheritProjectTags: Bool?
  public var title: String
  public var description: String?
  public var listID: UUID?
  public var parentID: UUID?
  public var isProject: Bool?
  public var deadlineDate: String?
  public var deadlineAt: Date?
  public var plannedDate: String?
  public var plannedAt: Date?
  public var durationMinutes: Int?
  public var reminderMode: ReminderMode?
  public var reminderMinutesBefore: Int?
  public var tagIDs: [UUID]
  public var ownTagIDs: [UUID]?
  public init(
    title: String = "", description: String? = nil, listID: UUID? = nil, parentID: UUID? = nil,
    deadlineDate: String? = nil, deadlineAt: Date? = nil, plannedAt: Date? = nil, plannedDate: String? = nil,
    durationMinutes: Int? = nil, reminderMode: ReminderMode? = nil,
    reminderMinutesBefore: Int? = nil,
    tagIDs: [UUID] = [], isProject: Bool? = nil, ownTagIDs: [UUID]? = nil
  ) {
    self.title = title
    self.description = description
    self.listID = listID
    self.parentID = parentID
    self.isProject = isProject
    self.deadlineDate = deadlineDate
    self.deadlineAt = deadlineAt
    self.plannedDate = plannedDate
    self.plannedAt = plannedAt
    self.durationMinutes = durationMinutes
    self.reminderMode = reminderMode
    self.reminderMinutesBefore = reminderMinutesBefore
    self.tagIDs = tagIDs
    self.ownTagIDs = ownTagIDs
  }
  public init(_ task: TaskRecord) {
    self.init(
      title: task.title, description: task.description, listID: task.listID,
      parentID: task.parentID,
      deadlineDate: task.deadlineDate, deadlineAt: task.deadlineAt, plannedAt: task.plannedAt, plannedDate: task.plannedDate,
      durationMinutes: task.durationMinutes, reminderMode: task.reminderMode,
      reminderMinutesBefore: task.reminderMinutesBefore, tagIDs: task.tagIDs, isProject: task.isProject, ownTagIDs: task.ownTagIDs)
  }
}

public struct BoardRecord: Codable, Identifiable, Hashable, Sendable {
  public var id: UUID
  public var name: String
  public var code: String?
  public var parentID: UUID?
  public var filterCompleted: Bool?
  public var tagIDs: [UUID]
  public var excludedInheritedTagIDs: [UUID]?
  public var createdAt: Date
  public var updatedAt: Date
  public init(id: UUID = UUID(), input: BoardInput, createdAt: Date = .now, code: String? = nil) {
    self.code = code
    self.id = id
    name = input.name
    parentID = input.parentID
    filterCompleted = input.filterCompleted
    tagIDs = input.tagIDs
    excludedInheritedTagIDs = input.excludedInheritedTagIDs
    self.createdAt = createdAt
    updatedAt = .now
  }
}
extension BoardRecord { public var isGeneral: Bool { code == "general" } }
public struct BoardInput: Codable, Sendable {
  public var name: String
  public var parentID: UUID?
  public var filterCompleted: Bool?
  public var tagIDs: [UUID]
  public var excludedInheritedTagIDs: [UUID]?
  public init(
    name: String = "", parentID: UUID? = nil, filterCompleted: Bool? = nil, tagIDs: [UUID] = [],
    excludedInheritedTagIDs: [UUID] = []
  ) {
    self.name = name
    self.parentID = parentID
    self.filterCompleted = filterCompleted
    self.tagIDs = tagIDs
    self.excludedInheritedTagIDs = excludedInheritedTagIDs
  }
  public init(_ list: BoardRecord) {
    self.init(
      name: list.name, parentID: list.parentID, filterCompleted: list.filterCompleted,
      tagIDs: list.tagIDs, excludedInheritedTagIDs: list.excludedInheritedTagIDs ?? [])
  }
}
public struct TaskList: Codable, Identifiable, Hashable, Sendable {
  public var id: UUID
  public var name: String
  public var position: Int
  public var boardID: UUID?
  public var createdAt: Date
  public var updatedAt: Date
  public init(id: UUID = UUID(), input: ListInput, createdAt: Date = .now, position: Int = 0) {
    self.position = position
    self.id = id
    name = input.name
    boardID = input.boardID
    self.createdAt = createdAt
    updatedAt = .now
  }
  private enum CodingKeys: String, CodingKey {
    case id, name, boardID, position, createdAt, updatedAt
  }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    name = try values.decode(String.self, forKey: .name)
    boardID = try values.decodeIfPresent(UUID.self, forKey: .boardID)
    position = try values.decodeIfPresent(Int.self, forKey: .position) ?? 0
    createdAt = try values.decode(Date.self, forKey: .createdAt)
    updatedAt = try values.decode(Date.self, forKey: .updatedAt)
  }
}
public struct ListInput: Codable, Sendable {
  public var name: String
  public var boardID: UUID?
  public init(name: String = "", boardID: UUID? = nil) {
    self.name = name
    self.boardID = boardID
  }
  public init(_ list: TaskList) { self.init(name: list.name, boardID: list.boardID) }
}
public struct TagRecord: Codable, Identifiable, Hashable, Sendable {
  public var id: UUID
  public var name: String
  public var color: String?
  public var createdAt: Date
  public var updatedAt: Date
  public init(id: UUID = UUID(), name: String, color: String?, createdAt: Date = .now) {
    self.id = id
    self.name = name
    self.color = color
    self.createdAt = createdAt
    updatedAt = .now
  }
}
public struct CommentRecord: Codable, Identifiable, Sendable {
  public var id: UUID
  public var taskID: UUID
  public var text: String
  public var images: [NoteImage]
  public var createdAt: Date
  public var updatedAt: Date
  public init(id: UUID = UUID(), taskID: UUID, text: String, images: [NoteImage] = [], createdAt: Date = .now) {
    self.id = id; self.taskID = taskID; self.text = text; self.images = images
    self.createdAt = createdAt; updatedAt = .now
  }
  private enum CodingKeys: String, CodingKey { case id, taskID, text, images, createdAt, updatedAt }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    taskID = try values.decode(UUID.self, forKey: .taskID)
    text = try values.decode(String.self, forKey: .text)
    images = try values.decodeIfPresent([NoteImage].self, forKey: .images) ?? []
    createdAt = try values.decode(Date.self, forKey: .createdAt)
    updatedAt = try values.decode(Date.self, forKey: .updatedAt)
  }
}

public struct UserRecord: Codable, Equatable, Sendable {
  public var id: UUID
  public var username: String
  public var avatarEmoji: String
  public var timeZone: String
  public var createdAt: Date
  public init(id: UUID = UUID(), username: String = "local", timeZone: String = TimeZone.current.identifier,
    avatarEmoji: String = "") {
    self.id = id; self.username = username; self.timeZone = timeZone
    self.avatarEmoji = avatarEmoji; createdAt = .now
  }
  private enum CodingKeys: String, CodingKey { case id, username, avatarEmoji, timeZone, createdAt }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    username = try values.decode(String.self, forKey: .username)
    avatarEmoji = try values.decodeIfPresent(String.self, forKey: .avatarEmoji) ?? ""
    timeZone = try values.decode(String.self, forKey: .timeZone)
    createdAt = try values.decode(Date.self, forKey: .createdAt)
  }
}
public struct Snapshot: Codable, Sendable {
  public var calendarBlocks: [CalendarBlockRecord]
  public var recurrenceExclusions: [UUID]?
  public var user: UserRecord
  public var tasks: [TaskRecord]
  public var boards: [BoardRecord]
  public var lists: [TaskList]
  public var tags: [TagRecord]
  public var comments: [CommentRecord]
  public var taskOrder: TaskOrder?
  public init(
    user: UserRecord = UserRecord(), tasks: [TaskRecord] = [], boards: [BoardRecord] = [],
    lists: [TaskList] = [],
    tags: [TagRecord] = [], comments: [CommentRecord] = [], taskOrder: TaskOrder? = nil, calendarBlocks: [CalendarBlockRecord] = []
  ) {
    self.user = user
    self.tasks = tasks
    self.boards = boards
    self.lists = lists
    self.tags = tags
    self.comments = comments
    self.calendarBlocks = calendarBlocks
    self.taskOrder = taskOrder
    TaskTagInheritance.refresh(&self.tasks)
  }
  public var actionableTasks: [TaskRecord] { TaskProjects.taskRecords(in: tasks).filter { !$0.isSkipped } }
  public var currentTasks: [TaskRecord] {
    let records = actionableTasks
    let now = Date.now
    var todayByTimeZone: [String: String] = [:]
    var available = Set<UUID>()
    for task in records {
      guard let recurrence = task.recurrence, !task.completed else {
        available.insert(task.id)
        continue
      }
      let today: String
      if let cached = todayByTimeZone[recurrence.rule.timeZone] { today = cached }
      else {
        today = recurrence.rule.day(now)
        todayByTimeZone[recurrence.rule.timeZone] = today
      }
      if task.isAvailable(on: today) { available.insert(task.id) }
    }
    let groups = Dictionary(grouping: records.filter { !$0.completed && $0.recurrence != nil }, by: { $0.recurrence!.seriesID })
    let upcoming = Set(groups.values.compactMap { tasks -> UUID? in
      guard !tasks.contains(where: { available.contains($0.id) }) else { return nil }
      return tasks.min { $0.recurrence!.date < $1.recurrence!.date }?.id
    })
    return records.filter { available.contains($0.id) || upcoming.contains($0.id) }
  }
  public var projects: [ProjectRecord] { TaskProjects.projects(in: tasks) }
  public var rootLists: [TaskList] { ListOrdering.sorted(lists) }
  public var generalBoard: BoardRecord? { boards.first(where: \.isGeneral) }
  public var owningBoards: [BoardRecord] { boards.filter { $0.parentID == nil } }
  private enum CodingKeys: String, CodingKey { case user, tasks, boards, lists, tags, comments, taskOrder, recurrenceExclusions, calendarBlocks }
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    calendarBlocks = try values.decodeIfPresent([CalendarBlockRecord].self, forKey: .calendarBlocks) ?? []
    user = try values.decode(UserRecord.self, forKey: .user)
    tasks = try values.decode([TaskRecord].self, forKey: .tasks)
    lists = try values.decode([TaskList].self, forKey: .lists)
    tags = try values.decode([TagRecord].self, forKey: .tags)
    comments = try values.decode([CommentRecord].self, forKey: .comments)
    taskOrder = try values.decodeIfPresent(TaskOrder.self, forKey: .taskOrder)
    recurrenceExclusions = try values.decodeIfPresent([UUID].self, forKey: .recurrenceExclusions)
    if let saved = try values.decodeIfPresent([BoardRecord].self, forKey: .boards) {
      boards = saved
    } else {
      let legacy = try values.decode([LegacyList].self, forKey: .lists)
      let general = BoardRecord(
        id: user.id, input: BoardInput(name: "Общая доска"), code: "general")
      boards = [general]
      let filterIDs = Set(legacy.filter { $0.parentID != nil }.map(\.id))
      for old in legacy where old.parentID != nil {
        boards.append(
          BoardRecord(
            id: old.id,
            input: BoardInput(
              name: old.name,
              parentID: old.parentID.flatMap { filterIDs.contains($0) ? $0 : nil } ?? general.id,
              filterCompleted: old.filterCompleted, tagIDs: old.tagIDs ?? []),
            createdAt: old.createdAt))
      }
      lists = lists.filter { !filterIDs.contains($0.id) }.map {
        var value = $0
        value.boardID = general.id
        return value
      }
    }
    TaskTagInheritance.refresh(&tasks)
  }
  private struct LegacyList: Decodable {
    var id: UUID
    var name: String
    var parentID: UUID?
    var filterCompleted: Bool?
    var tagIDs: [UUID]?
    var createdAt: Date
  }

}

public enum Change: Sendable {
  case restore(ChangeResult)
  case task(UUID?, TaskInput)
  case completed(UUID, Bool, at: Date? = nil)
  case calendarBlock(UUID?, CalendarBlockInput)
  case calendarBlockOccurrence(UUID, occurrenceDate: String, startsAt: Date, durationMinutes: Int)
  case resetCalendarBlockOccurrence(UUID, occurrenceDate: String)
  case board(UUID?, BoardInput)
  case list(UUID?, ListInput)
  case tag(UUID?, name: String, color: String)
  case comment(UUID?, taskID: UUID, text: String, images: [NoteImage]? = nil)
  case recurrenceAction(UUID, String, at: Date? = nil)
  case deleteTask(UUID)
  case deleteCalendarBlock(UUID)
  case deleteBoard(UUID)
  case deleteList(UUID)
  case deleteTag(UUID)
  case deleteComment(UUID)
}
public enum ResourceKind: Sendable { case task, board, list, tag, comment, calendarBlock }
public enum ChangeResult: Sendable {
  case task(TaskRecord)
  case calendarBlock(CalendarBlockRecord)
  case board(BoardRecord)
  case list(TaskList)
  case tag(TagRecord)
  case comment(CommentRecord)
  case deleted(ResourceKind, UUID)
}
public protocol TrackerRepository: Sendable {
  func load() async throws -> Snapshot
  func apply(_ change: Change) async throws -> ChangeResult
}
public struct LegacyTask: Sendable {
  public let id: UUID
  public let input: TaskInput
  public let completed: Bool
  public init(id: UUID, input: TaskInput, completed: Bool) {
    self.id = id
    self.input = input
    self.completed = completed
  }
}
