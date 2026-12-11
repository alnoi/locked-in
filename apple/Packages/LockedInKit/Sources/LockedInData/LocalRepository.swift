import Foundation
import LockedInDomain

public actor LocalRepository: TrackerRepository, CustomScriptImportRepository, CompletedTaskHistoryRepository {
  private struct Archive: Codable {
    init() {}
    private enum CodingKeys: String, CodingKey {
      case snapshot, deletedTasks, deletedBoards, deletedLists, deletedTags, deletedComments, deletedSeries, deletedCalendarBlocks, scriptImports
    }
    init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      snapshot = try values.decode(Snapshot.self, forKey: .snapshot)
      scriptImports = try values.decodeIfPresent([String: ScriptImportLedger].self, forKey: .scriptImports)
      deletedCalendarBlocks = try values.decodeIfPresent([CalendarBlockRecord].self, forKey: .deletedCalendarBlocks) ?? []
      deletedSeries = try values.decodeIfPresent([UUID: [TaskRecord]].self, forKey: .deletedSeries) ?? [:]
      deletedTasks = try values.decodeIfPresent([TaskRecord].self, forKey: .deletedTasks) ?? []
      deletedBoards = try values.decodeIfPresent([BoardRecord].self, forKey: .deletedBoards) ?? []
      deletedLists = try values.decodeIfPresent([TaskList].self, forKey: .deletedLists) ?? []
      deletedTags = try values.decodeIfPresent([TagRecord].self, forKey: .deletedTags) ?? []
      deletedComments =
        try values.decodeIfPresent([CommentRecord].self, forKey: .deletedComments) ?? []
    }
    var snapshot = Snapshot()
    var deletedSeries: [UUID: [TaskRecord]] = [:]
    var deletedCalendarBlocks: [CalendarBlockRecord] = []
    var deletedTasks: [TaskRecord] = []
    var deletedBoards: [BoardRecord] = []
    var deletedLists: [TaskList] = []
    var deletedTags: [TagRecord] = []
    var deletedComments: [CommentRecord] = []
    var scriptImports: [String: ScriptImportLedger]?
  }
  private let file: URL
  private var archive: Archive?
  public init(file: URL) { self.file = file }
  public func load() throws -> Snapshot {
    if let archive { return archive.snapshot }
    let value: Archive
    if FileManager.default.fileExists(atPath: file.path) {
      let data = try Data(contentsOf: file)
      value = try JSONCodec.decoder().decode(Archive.self, from: data)
      if let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        let snapshot = root["snapshot"] as? [String: Any], snapshot["boards"] == nil
      {
        let backup = file.appendingPathExtension("before_boards")
        if !FileManager.default.fileExists(atPath: backup.path) {
          try data.write(to: backup, options: .withoutOverwriting)
        }
        try persist(value)
      }
    } else {
      var created = Archive()
      created.snapshot.boards = [
        BoardRecord(input: BoardInput(name: "Общая доска"), code: "general")
      ]
      value = created
      try persist(value)
    }
    archive = value
    return value.snapshot
  }
  public func completedTaskHistory(limit: Int, offset: Int) throws -> CompletedTaskHistoryPage {
    guard (1...200).contains(limit), offset >= 0 else { throw RequestFailure.invalidRequest }
    return CompletedTaskHistory.page(tasks: try load().tasks, limit: limit, offset: offset)
  }
  public func scriptState(integrationID: UUID) throws -> ScriptJSONValue {
    _ = try load()
    return archive?.scriptImports?[integrationID.uuidString]?.state ?? .object([:])
  }
  public func previewScript(_ batch: ScriptImportResult, integrationID: UUID, listID: UUID?,
    projectID: UUID?, tagIDs: [UUID]) throws -> ScriptImportReceipt {
    let snapshot = try load()
    let previous = archive?.scriptImports?[integrationID.uuidString] ?? ScriptImportLedger()
    let plan = try ScriptImportPlan.prepare(batch, integrationID: integrationID, listID: listID, projectID: projectID,
      tagIDs: tagIDs, snapshot: snapshot, previous: previous, deletedIDs: Set(archive?.deletedTasks.map(\.id) ?? []))
    var projected = snapshot
    projected.tasks.append(contentsOf: plan.tasks)
    projected.comments.append(contentsOf: plan.comments)
    return ScriptImportReceipt(snapshot: projected, created: plan.tasks.count, skipped: plan.skipped,
      createdIDs: plan.tasks.map(\.id))
  }
  public func importScript(_ batch: ScriptImportResult, integrationID: UUID, listID: UUID?,
    projectID: UUID?, tagIDs: [UUID]) throws -> ScriptImportReceipt {
    let snapshot = try load()
    var next = archive!
    let previous = next.scriptImports?[integrationID.uuidString] ?? ScriptImportLedger()
    let plan = try ScriptImportPlan.prepare(batch, integrationID: integrationID, listID: listID, projectID: projectID,
      tagIDs: tagIDs, snapshot: snapshot, previous: previous, deletedIDs: Set(next.deletedTasks.map(\.id)))
    next.snapshot.tasks.append(contentsOf: plan.tasks)
    next.snapshot.comments.append(contentsOf: plan.comments)
    if next.scriptImports == nil { next.scriptImports = [:] }
    next.scriptImports?[integrationID.uuidString] = plan.ledger
    try persist(next)
    archive = next
    return ScriptImportReceipt(snapshot: next.snapshot, created: plan.tasks.count, skipped: plan.skipped,
      createdIDs: plan.tasks.map(\.id))
  }
  public func apply(_ change: Change) throws -> ChangeResult {
    let snapshot = try load()
    try CompletedTaskRules.validate(change, in: snapshot)
    var next = archive!
    let result: ChangeResult
    switch change {
    case .restore(let record):
      switch record {
      case .task(let value):
        try TrackerRules.validate(TaskInput(value), id: value.id, in: snapshot)
        next.deletedTasks.removeAll { $0.id == value.id }
      case .calendarBlock(let value):
        try CalendarBlocks.validate(CalendarBlockInput(value))
        next.deletedCalendarBlocks.removeAll { $0.id == value.id }
      case .board(let value):
        try TrackerRules.validate(BoardInput(value), id: value.id, in: snapshot)
        next.deletedBoards.removeAll { $0.id == value.id }
      case .list(let value):
        try TrackerRules.validate(ListInput(name: value.name, boardID: value.boardID), id: value.id, in: snapshot)
        next.deletedLists.removeAll { $0.id == value.id }
      case .tag(let value): next.deletedTags.removeAll { $0.id == value.id }
      case .comment(let value):
        guard snapshot.tasks.contains(where: { $0.id == value.taskID }) else { throw TrackerError.notFound }
        next.deletedComments.removeAll { $0.id == value.id }
      case .deleted: throw TrackerError.notFound
      }
      result = record
    case .task(let id, let input):
      let input = TrackerRules.inheritingProjectTags(input, id: id, in: snapshot)
      try TrackerRules.validate(input, id: id, in: snapshot)
      let existing = snapshot.tasks.first { $0.id == id }
      if id != nil && existing == nil { throw TrackerError.notFound }
      var record = TaskRecord(id: id ?? UUID(), input: input, completed: existing?.completed ?? false, createdAt: existing?.createdAt ?? .now, completedAt: existing?.completedAt)
      record.adoptRecurrence(from: input, previous: existing)
      result = .task(record)
    case .completed(let id, let completed, let completedAt):
      guard var task = snapshot.tasks.first(where: { $0.id == id }) else {
        throw TrackerError.notFound
      }
      task.setCompleted(completed, at: completedAt ?? .now)
      result = .task(task)
    case .recurrenceAction(let id, let action, let at):
      if action == "restoreFuture" {
        guard let removed = next.deletedSeries.removeValue(forKey: id), let restored = removed.first(where: { $0.id == id }), let seriesID = restored.recurrence?.seriesID else { throw TrackerError.notFound }
        let ids = Set(removed.map(\.id))
        next.snapshot.tasks.removeAll { ids.contains($0.id) }
        next.snapshot.tasks.append(contentsOf: removed)
        for i in next.snapshot.tasks.indices where next.snapshot.tasks[i].recurrence?.seriesID == seriesID { next.snapshot.tasks[i].recurrence?.active = true }
        result = .task(next.snapshot.tasks.first { $0.id == id }!)
      } else {
        if action == "deleteFuture", let recurrence = snapshot.tasks.first(where: { $0.id == id })?.recurrence {
          next.deletedSeries[id] = snapshot.tasks.filter { $0.recurrence?.seriesID == recurrence.seriesID && ($0.recurrence?.index ?? -1) >= recurrence.index && ($0.id == id || !$0.completed) }
        }
        result = try next.snapshot.recurrenceAction(id, action: action, at: at ?? .now)
      }
    case .calendarBlock(let id, let input):
      try CalendarBlocks.validate(input)
      let existing = snapshot.calendarBlocks.first { $0.id == id }
      if id != nil && existing == nil { throw TrackerError.notFound }
      var block = CalendarBlockRecord(id: id ?? input.id ?? UUID(), input: input, createdAt: existing?.createdAt ?? .now)
      block.exceptions = existing?.exceptions
      result = .calendarBlock(block)
    case .calendarBlockOccurrence(let id, let date, let startsAt, let duration):
      guard let block = snapshot.calendarBlocks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
      result = .calendarBlock(try CalendarBlocks.settingOccurrence(block, occurrenceDate: date, startsAt: startsAt, durationMinutes: duration))
    case .resetCalendarBlockOccurrence(let id, let date):
      guard let block = snapshot.calendarBlocks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
      result = .calendarBlock(try CalendarBlocks.resettingOccurrence(block, occurrenceDate: date))
    case .board(let id, let input):
      try TrackerRules.validate(input, id: id, in: snapshot)
      let existing = snapshot.boards.first { $0.id == id }
      if id != nil && existing == nil { throw TrackerError.notFound }
      if existing?.isGeneral == true
        && (input.parentID != nil || !input.tagIDs.isEmpty || input.filterCompleted != nil)
      {
        throw TrackerError.validation("Общая доска не может быть дочерней или иметь фильтр.")
      }
      result = .board(
        BoardRecord(
          id: id ?? UUID(), input: input, createdAt: existing?.createdAt ?? .now,
          code: existing?.code))
    case .list(let id, var input):
      if input.boardID == nil { input.boardID = snapshot.generalBoard?.id }
      try TrackerRules.validate(input, id: id, in: snapshot)
      let existing = snapshot.lists.first { $0.id == id }
      if id != nil && existing == nil { throw TrackerError.notFound }
      result = .list(
        TaskList(
          id: id ?? UUID(), input: input, createdAt: existing?.createdAt ?? .now,
          position: existing?.position ?? ((snapshot.lists.map(\.position).max() ?? -1) + 1)))
    case .tag(let id, let name, let color):
      try TrackerRules.name(name)
      if color.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) == nil {
        throw TrackerError.validation("Выбери цвет тега.")
      }
      let existing = snapshot.tags.first { $0.id == id }
      if id != nil && existing == nil { throw TrackerError.notFound }
      result = .tag(
        TagRecord(
          id: id ?? UUID(), name: name, color: color, createdAt: existing?.createdAt ?? .now))
    case .comment(let id, let taskID, let text, let images):
      guard snapshot.tasks.contains(where: { $0.id == taskID }) else { throw TrackerError.notFound }
      let existing = snapshot.comments.first { $0.id == id }
      let selectedImages = images ?? existing?.images ?? []
      guard text.count <= 20000, selectedImages.count <= NoteAttachmentRules.maxCount,
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !selectedImages.isEmpty else {
        throw TrackerError.validation("Добавь текст или файл. В заметке — до 20000 символов и 5 вложений.")
      }
      try NoteAttachmentRules.validate(selectedImages)
      let savedImages = try selectedImages.map { image -> NoteImage in
        if image.data != nil, existing?.images.contains(where: { $0.id == image.id }) != true, image.byteSize > NoteAttachmentRules.maxBytes {
          throw TrackerError.validation("Размер одного файла — до 5 МБ.")
        }
        let image = image.data == nil ? (existing?.images.first { $0.id == image.id } ?? image) : image
        guard let data = image.data, data.count <= NoteAttachmentRules.maxStoredBytes else { throw RequestFailure.invalidAttachment }
        return image
      }
      if id != nil && existing == nil { throw TrackerError.notFound }
      result = .comment(
        CommentRecord(
          id: id ?? UUID(), taskID: taskID, text: text, images: savedImages, createdAt: existing?.createdAt ?? .now))
    case .deleteTask(let id):
      guard let task = snapshot.tasks.first(where: { $0.id == id }) else {
        throw TrackerError.notFound
      }
      if snapshot.tasks.contains(where: { $0.parentID == id }) {
        throw TrackerError.conflict("Сначала перенеси или удали дочерние задачи.")
      }
      next.deletedTasks.append(task)
      next.deletedComments.append(contentsOf: snapshot.comments.filter { $0.taskID == id })
      result = .deleted(.task, id)
    case .deleteCalendarBlock(let id):
      guard let block = snapshot.calendarBlocks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
      next.deletedCalendarBlocks.append(block)
      result = .deleted(.calendarBlock, id)
    case .deleteBoard(let id):
      guard let board = snapshot.boards.first(where: { $0.id == id }) else {
        throw TrackerError.notFound
      }
      if board.isGeneral || snapshot.boards.contains(where: { $0.parentID == id })
        || snapshot.lists.contains(where: { $0.boardID == id })
      {
        throw TrackerError.conflict(
          "Общую доску, доску со списками или дочерними досками удалить нельзя.")
      }
      next.deletedBoards.append(board)
      result = .deleted(.board, id)
    case .deleteList(let id):
      guard let list = snapshot.lists.first(where: { $0.id == id }) else {
        throw TrackerError.notFound
      }
      next.deletedLists.append(list)
      result = .deleted(.list, id)
    case .deleteTag(let id):
      guard let tag = snapshot.tags.first(where: { $0.id == id }) else {
        throw TrackerError.notFound
      }
      if snapshot.tasks.contains(where: { $0.tagIDs.contains(id) })
        || snapshot.boards.contains(where: { $0.tagIDs.contains(id) })
      {
        throw TrackerError.conflict("Сначала убери тег из задач и фильтров списков.")
      }
      next.deletedTags.append(tag)
      result = .deleted(.tag, id)
    case .deleteComment(let id):
      guard let comment = snapshot.comments.first(where: { $0.id == id }) else {
        throw TrackerError.notFound
      }
      next.deletedComments.append(comment)
      result = .deleted(.comment, id)
    }
    next.snapshot.receive(result)
    try persist(next)
    archive = next
    return result
  }
  private func persist(_ archive: Archive) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONCodec.encoder().encode(archive).write(to: file, options: .atomic)
  }
}
