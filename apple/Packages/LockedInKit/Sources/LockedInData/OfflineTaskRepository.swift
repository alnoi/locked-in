import Foundation
import LockedInDomain

public actor OfflineTaskRepository: TrackerRepository, TaskOrderRepository, CustomScriptImportRepository, CompletedTaskHistoryRepository {
  private struct Pending: Codable {
    var version = UUID()
    var task: TaskRecord
    var base: TaskRecord?
    var isNew: Bool
    var deleted = false
    var restoring: Bool?
    var inheritedTagsDisabled: Bool?
    var restoredComments: [CommentRecord]?
    var recurrenceAction: String?
    var recurrenceEventAt: Date?
    var completionRequested: Bool?
  }
  private struct PendingTaskOrder: Codable {
    var version = UUID()
    var taskIDs: [UUID]
    var initializeOnly: Bool
  }
  private struct Archive: Codable {
    var snapshot: Snapshot
    var pending: [Pending] = []
    var pendingTaskOrder: PendingTaskOrder?
    var scriptImports: [String: ScriptImportLedger]?
    var pendingImportNotes: [ScriptPendingNote]?
  }
  private let remote: any TaskSyncRemote
  private let file: URL
  private let seedFile: URL?
  private let orderSpace: String?
  private var archive: Archive?
  private var serverTasks: [UUID: TaskRecord] = [:]
  private var syncing = false
  private var offline = true
  private var issue: String?
  public init(remote: any TaskSyncRemote, file: URL, seedFile: URL? = nil, orderSpace: String? = nil) {
    self.remote = remote; self.file = file; self.seedFile = seedFile; self.orderSpace = orderSpace
  }
  public func restore() throws -> Snapshot? {
    if archive == nil {
      if FileManager.default.fileExists(atPath: file.path) {
        archive = try JSONCodec.decoder().decode(Archive.self, from: Data(contentsOf: file))
      } else if let seedFile, FileManager.default.fileExists(atPath: seedFile.path) {
        archive = Archive(snapshot: try JSONCodec.decoder().decode(Snapshot.self, from: Data(contentsOf: seedFile)))
      }
    }
    if var value = archive {
      for index in value.pending.indices where value.pending[index].task.ownTagIDs == nil {
        value.pending[index].task.ownTagIDs = TaskTagInheritance.ownTags(value.pending[index].task, in: value.snapshot.tasks)
        if let base = value.pending[index].base, base.ownTagIDs == nil {
          value.pending[index].base?.ownTagIDs = TaskTagInheritance.ownTags(base, in: value.snapshot.tasks)
        }
      }
      archive = value
    }
    return archive?.snapshot
  }
  public func status() -> TaskSyncStatus {
    TaskSyncStatus(pendingTaskIDs: Set(archive?.pending.map { $0.task.id } ?? [])
      .union(archive?.pendingImportNotes?.filter { $0.deleted != true || $0.serverID != nil }.map { $0.comment.taskID } ?? []), hasPendingTaskOrder: archive?.pendingTaskOrder != nil, isOffline: offline, issue: issue)
  }
  public func load() async throws -> Snapshot {
    _ = try restore()
    if syncing, let archive { return archive.snapshot }
    syncing = true
    defer { syncing = false }
    do {
      let remoteSnapshot = try await remote.load()
      var next = archive ?? Archive(snapshot: remoteSnapshot)
      guard (next.pending.isEmpty && next.pendingTaskOrder == nil && (next.pendingImportNotes?.isEmpty ?? true))
        || next.snapshot.user.id == remoteSnapshot.user.id else {
        throw TrackerError.conflict("На сервере другой пользователь. Несинхронизированные задачи сохранены на устройстве.")
      }
      serverTasks = Dictionary(uniqueKeysWithValues: remoteSnapshot.tasks.map { ($0.id, $0) })
      if next.snapshot.user.id != remoteSnapshot.user.id { next.scriptImports = nil }
      next.snapshot = remoteSnapshot
      seedTaskOrder(&next)
      overlayPending(&next)
      try save(next)
      offline = false
      issue = nil
      let parentsFirst = next.pending.filter { !$0.deleted && $0.task.parentID == nil }
      let remaining = next.pending.filter { $0.deleted || $0.task.parentID != nil }
      let ids = (parentsFirst + remaining).map { $0.task.id }
      for id in ids {
        guard let pending = archive?.pending.first(where: { $0.task.id == id }) else { continue }
        do { try await send(pending) }
        catch {
          if (error as? AuthenticationError) == .sessionExpired { throw error }
          if SyncConnectionError.isRetryable(error) {
            offline = UserFacingErrors.isConnectionFailure(error)
            issue = offline ? nil : UserFacingErrors.message(error)
            break
          }
          issue = UserFacingErrors.message(error)
        }
      }
      if !offline {
        for note in archive?.pendingImportNotes ?? [] {
          guard archive?.pendingImportNotes?.contains(where: { $0.comment.id == note.comment.id }) == true,
            archive?.pending.contains(where: { $0.task.id == note.comment.taskID }) != true else { continue }
          do { try await sendImportedNote(note, knownComments: remoteSnapshot.comments) }
          catch {
            if (error as? AuthenticationError) == .sessionExpired { throw error }
            if SyncConnectionError.isRetryable(error) {
              offline = UserFacingErrors.isConnectionFailure(error)
              issue = offline ? nil : UserFacingErrors.message(error)
              break
            }
            issue = UserFacingErrors.message(error)
          }
        }
      }
      if archive?.pending.isEmpty == true, let order = archive?.pendingTaskOrder {
        do { try await sendTaskOrder(order) }
        catch {
          if (error as? AuthenticationError) == .sessionExpired { throw error }
          offline = UserFacingErrors.isConnectionFailure(error)
          issue = offline ? nil : UserFacingErrors.message(error)
        }
      }
      return archive!.snapshot
    } catch {
      if SyncConnectionError.isRetryable(error), let archive {
        offline = UserFacingErrors.isConnectionFailure(error)
        issue = offline ? nil : UserFacingErrors.message(error)
        return archive.snapshot
      }
      throw error
    }
  }
  public func completedTaskHistory(limit: Int, offset: Int) async throws -> CompletedTaskHistoryPage {
    guard (1...200).contains(limit), offset >= 0 else { throw RequestFailure.invalidRequest }
    _ = try restore()
    if archive?.pending.isEmpty == false, let cached = cachedCompletedTaskHistory(limit: limit, offset: offset) {
      return cached
    }
    guard let remote = remote as? any CompletedTaskHistoryRepository else {
      if let cached = cachedCompletedTaskHistory(limit: limit, offset: offset) { return cached }
      throw RequestFailure.unsupportedAction
    }
    let cachedTaskIDs = Set(archive?.snapshot.tasks.map(\.id) ?? [])
    let page: CompletedTaskHistoryPage
    do {
      page = try await remote.completedTaskHistory(limit: limit, offset: offset)
      try Task.checkCancellation()
    } catch {
      if UserFacingErrors.isConnectionFailure(error),
        let cached = cachedCompletedTaskHistory(limit: limit, offset: offset) { return cached }
      throw error
    }
    if archive?.pending.isEmpty == false, let cached = cachedCompletedTaskHistory(limit: limit, offset: offset) {
      return cached
    }
    guard var next = archive else { return page }
    var indices = Dictionary(uniqueKeysWithValues: next.snapshot.tasks.enumerated().map { ($0.element.id, $0.offset) })
    var changed = false
    var hasNewerCache = false
    var accepted: [TaskRecord] = []
    for task in page.items {
      if let index = indices[task.id] {
        let cached = next.snapshot.tasks[index]
        if cached.updatedAt > task.updatedAt { hasNewerCache = true; continue }
        if task.updatedAt > cached.updatedAt {
          next.snapshot.tasks[index] = task
          changed = true
        }
      } else {
        // A task removed while the request was in flight must not return from an older page.
        if cachedTaskIDs.contains(task.id) { hasNewerCache = true; continue }
        indices[task.id] = next.snapshot.tasks.count
        next.snapshot.tasks.append(task)
        changed = true
      }
      accepted.append(task)
    }
    if changed { try save(next) }
    for task in accepted where serverTasks[task.id].map({ $0.updatedAt <= task.updatedAt }) ?? true {
      serverTasks[task.id] = task
    }
    if hasNewerCache {
      return CompletedTaskHistory.page(tasks: next.snapshot.tasks, limit: limit, offset: offset, isCached: true)
    }
    return page
  }
  private func cachedCompletedTaskHistory(limit: Int, offset: Int) -> CompletedTaskHistoryPage? {
    archive.map { CompletedTaskHistory.page(tasks: $0.snapshot.tasks, limit: limit, offset: offset, isCached: true) }
  }
  public func scriptState(integrationID: UUID) throws -> ScriptJSONValue {
    _ = try restore()
    return archive?.scriptImports?[integrationID.uuidString]?.state ?? .object([:])
  }
  public func previewScript(_ batch: ScriptImportResult, integrationID: UUID, listID: UUID?,
    projectID: UUID?, tagIDs: [UUID]) throws -> ScriptImportReceipt {
    guard let snapshot = try restore() else {
      throw TrackerError.validation("Сначала подключись к серверу, чтобы загрузить данные пользователя.")
    }
    let previous = archive?.scriptImports?[integrationID.uuidString] ?? ScriptImportLedger()
    let plan = try ScriptImportPlan.prepare(batch, integrationID: integrationID, listID: listID, projectID: projectID,
      tagIDs: tagIDs, snapshot: snapshot, previous: previous,
      deletedIDs: Set(archive?.pending.filter(\.deleted).map { $0.task.id } ?? []))
    var projected = snapshot
    projected.tasks.append(contentsOf: plan.tasks)
    projected.comments.append(contentsOf: plan.comments)
    return ScriptImportReceipt(snapshot: projected, created: plan.tasks.count, skipped: plan.skipped,
      createdIDs: plan.tasks.map(\.id))
  }
  public func importScript(_ batch: ScriptImportResult, integrationID: UUID, listID: UUID?,
    projectID: UUID?, tagIDs: [UUID]) throws -> ScriptImportReceipt {
    guard let snapshot = try restore() else {
      throw TrackerError.validation("Сначала подключись к серверу, чтобы загрузить данные пользователя.")
    }
    var next = archive!
    let previous = next.scriptImports?[integrationID.uuidString] ?? ScriptImportLedger()
    let plan = try ScriptImportPlan.prepare(batch, integrationID: integrationID, listID: listID, projectID: projectID,
      tagIDs: tagIDs, snapshot: snapshot, previous: previous,
      deletedIDs: Set(next.pending.filter(\.deleted).map { $0.task.id }))
    next.snapshot.tasks.append(contentsOf: plan.tasks)
    next.snapshot.comments.append(contentsOf: plan.comments)
    next.pending.append(contentsOf: plan.tasks.map { Pending(task: $0, base: nil, isNew: true) })
    if next.pendingImportNotes == nil { next.pendingImportNotes = [] }
    next.pendingImportNotes?.append(contentsOf: plan.comments.map { ScriptPendingNote(comment: $0) })
    if next.scriptImports == nil { next.scriptImports = [:] }
    next.scriptImports?[integrationID.uuidString] = plan.ledger
    try save(next)
    return ScriptImportReceipt(snapshot: next.snapshot, created: plan.tasks.count, skipped: plan.skipped,
      createdIDs: plan.tasks.map(\.id))
  }
  public func apply(_ change: Change) async throws -> ChangeResult {
    guard let snapshot = try restore() else {
      throw TrackerError.validation("Сначала подключись к серверу, чтобы загрузить данные пользователя.")
    }
    try CompletedTaskRules.validate(change, in: snapshot)
    if let localNoteResult = try updateImportedNote(change, snapshot: snapshot) { return localNoteResult }
    if case .comment(_, let taskID, _, _) = change,
      let pending = archive?.pending.first(where: { $0.task.id == taskID }) {
      guard !offline else { throw SyncConnectionError.connectionRequired }
      do {
        if let parentID = pending.task.parentID,
          let parent = archive?.pending.first(where: { $0.task.id == parentID }) {
          try await send(parent)
        }
        if let current = archive?.pending.first(where: { $0.task.id == taskID }) {
          try await send(current)
        }
      } catch {
        if UserFacingErrors.isConnectionFailure(error) {
          offline = true
          throw SyncConnectionError.connectionRequired
        }
        throw error
      }
    }
    if case .task(let id, let input) = change,
      input.recurrence != nil || input.clearRecurrence == true || input.recurrenceScope == "future" {
      guard !offline else { throw SyncConnectionError.connectionRequired }
      for target in [input.parentID, id].compactMap({ $0 }) {
        if let pending = archive?.pending.first(where: { $0.task.id == target }) { try await send(pending) }
      }
      let saved: TaskRecord
      if let id {
        guard case .task(let value) = try await remote.apply(.task(id, input)) else { throw TrackerError.notFound }
        saved = value
      } else { saved = try await remote.createTask(id: UUID(), input: input) }
      var latest = archive!; latest.snapshot.receive(.task(saved)); overlayPending(&latest); try save(latest)
      return .task(saved)
    }
    var next = archive!
    let result: ChangeResult
    let task: TaskRecord
    var isNew = false
    var deleted = false
    var restoring = false
    var inheritedTagsDisabled = false
    var recurrenceAction: String?
    switch change {
    case .restore(.task(let restored)):
      try TrackerRules.validate(TaskInput(restored), id: restored.id, in: snapshot)
      task = restored
      restoring = true
      result = .task(restored)

    case .task(let id, let input):
      inheritedTagsDisabled = input.inheritProjectTags == false
      let input = TrackerRules.inheritingProjectTags(input, id: id, in: snapshot)
      try TrackerRules.validate(input, id: id, in: snapshot)
      let existing = snapshot.tasks.first { $0.id == id }
      if id != nil && existing == nil { throw TrackerError.notFound }
      var record = TaskRecord(id: id ?? UUID(), input: input, completed: existing?.completed ?? false,
        createdAt: existing?.createdAt ?? .now, completedAt: existing?.completedAt)
      record.adoptRecurrence(from: input, previous: existing)
      task = record
      isNew = id == nil
      result = .task(task)
    case .restore(.comment(let comment)):
      if comment.id == ScriptImportPlan.noteID(owner: snapshot.user.id, taskID: comment.taskID),
        next.scriptImports?.values.contains(where: { $0.importedIDs.values.contains(comment.taskID) }) == true,
        snapshot.tasks.contains(where: { $0.id == comment.taskID }) {
        if next.pendingImportNotes == nil { next.pendingImportNotes = [] }
        var note = next.pendingImportNotes?.first(where: { $0.comment.id == comment.id }) ?? ScriptPendingNote(comment: comment)
        note.comment = comment; note.deleted = nil; note.version = UUID()
        next.pendingImportNotes?.removeAll { $0.comment.id == comment.id }
        next.pendingImportNotes?.append(note)
        next.snapshot.receive(.comment(comment))
        try save(next)
        return .comment(comment)
      }
      if let index = next.pending.firstIndex(where: { $0.task.id == comment.taskID && $0.restoring == true }) {
        var comments = next.pending[index].restoredComments ?? []
        comments.removeAll { $0.id == comment.id }
        comments.append(comment)
        next.pending[index].restoredComments = comments
        next.snapshot.receive(.comment(comment))
        try save(next)
        return .comment(comment)
      }
      guard !offline else { throw SyncConnectionError.connectionRequired }
      let response = try await remote.apply(change)
      next.snapshot.receive(response)
      try save(next)
      return response
    case .completed(let id, let completed, let completedAt):
      guard var current = snapshot.tasks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
      current.setCompleted(completed, at: completedAt ?? .now)
      task = current
      result = .task(current)
    case .recurrenceAction(let id, let action, let at) where action == "skip" || action == "unskip":
      let actionResult = try next.snapshot.recurrenceAction(id, action: action, at: at ?? .now)
      guard case .task(let changed) = actionResult else { throw TrackerError.notFound }
      task = changed; result = actionResult; recurrenceAction = action
    case .deleteTask(let id):
      guard let current = snapshot.tasks.first(where: { $0.id == id }) else { throw TrackerError.notFound }
      guard !snapshot.tasks.contains(where: { $0.parentID == id }) else {
        throw TrackerError.conflict("Сначала перенеси или удали дочерние задачи.")
      }
      task = current; deleted = true
      result = .deleted(.task, id)
    default:
      guard !offline else { throw SyncConnectionError.connectionRequired }
      let response: ChangeResult
      do { response = try await remote.apply(change) }
      catch {
        if UserFacingErrors.isConnectionFailure(error) {
          offline = true
          throw SyncConnectionError.connectionRequired
        }
        throw error
      }
      var latest = archive!
      if case .recurrenceAction(let id, let action, let at) = change, action != "restoreFuture" { _ = try latest.snapshot.recurrenceAction(id, action: action, at: at ?? .now) }
      latest.snapshot.receive(response)
      if case .deleteList(let id) = change {
        for index in latest.pending.indices where latest.pending[index].task.listID == id {
          latest.pending[index].task.listID = nil
          if latest.pending[index].base?.listID == id { latest.pending[index].base?.listID = nil }
          latest.pending[index].version = UUID()
        }
        for taskID in Array(serverTasks.keys) where serverTasks[taskID]?.listID == id {
          serverTasks[taskID]?.listID = nil
        }
      }
      overlayPending(&latest)
      try save(latest)
      return response
    }
    if let index = next.pending.firstIndex(where: { $0.task.id == task.id }) {
      next.pending[index].version = UUID()
      if let recurrenceAction { next.pending[index].recurrenceAction = recurrenceAction }
      next.pending[index].task = task
      next.pending[index].deleted = deleted
      if restoring { next.pending[index].restoring = true }
      next.pending[index].inheritedTagsDisabled = inheritedTagsDisabled
    } else {
      next.pending.append(Pending(task: task, base: snapshot.tasks.first { $0.id == task.id }, isNew: isNew, deleted: deleted, restoring: restoring, inheritedTagsDisabled: inheritedTagsDisabled))
    }
    if let index = next.pending.firstIndex(where: { $0.task.id == task.id }) {
      if let recurrenceAction {
        next.pending[index].recurrenceAction = recurrenceAction
        next.pending[index].recurrenceEventAt = task.updatedAt
      }
      if case .completed = change {
        next.pending[index].completionRequested = task.completed
        next.pending[index].recurrenceAction = nil
        next.pending[index].recurrenceEventAt = task.completedAt ?? task.recurrence?.completedAt ?? task.updatedAt
      }
      if deleted || restoring {
        next.pending[index].recurrenceAction = nil
        next.pending[index].completionRequested = nil
      }
    }
    if deleted {
      next.pendingImportNotes?.removeAll { $0.comment.taskID == task.id && $0.sentText == nil && $0.serverID == nil }
      for index in next.pendingImportNotes?.indices ?? 0..<0 where next.pendingImportNotes?[index].comment.taskID == task.id {
        next.pendingImportNotes?[index].deleted = true
        next.pendingImportNotes?[index].version = UUID()
      }
    }
    next.snapshot.receive(result)
    for updated in next.snapshot.tasks where updated.id != task.id {
      guard let previous = snapshot.tasks.first(where: { $0.id == updated.id }),
        previous.deadlineDate != updated.deadlineDate || previous.deadlineAt != updated.deadlineAt else { continue }
      if let index = next.pending.firstIndex(where: { $0.task.id == updated.id }) {
        next.pending[index].task.deadlineDate = updated.deadlineDate
        next.pending[index].task.deadlineAt = updated.deadlineAt
        next.pending[index].task.reminderMode = updated.reminderMode
        next.pending[index].version = UUID()
      } else {
        next.pending.append(Pending(task: updated, base: previous, isNew: false))
      }
    }
    try save(next)
    return result
  }
  private func send(_ pending: Pending) async throws {
    let result: ChangeResult
    if pending.deleted {
      do { _ = try await remote.apply(.deleteTask(pending.task.id)) }
      catch {
        guard let tracker = error as? TrackerError, case .notFound = tracker else { throw error }
      }
      result = .deleted(.task, pending.task.id)
    } else {
      var serverTask = serverTasks[pending.task.id]
      if pending.restoring == true && !pending.isNew {
        do {
          guard case .task(let restored) = try await remote.apply(.restore(.task(pending.task))) else {
            throw TrackerError.validation("Сервер вернул неожиданный ответ при восстановлении задачи.")
          }
          serverTask = restored
        } catch {
          guard let tracker = error as? TrackerError, case .notFound = tracker else { throw error }
          if let parentID = pending.task.parentID, serverTasks[parentID]?.completed == true {
            throw TrackerError.conflict("Завершённую задачу нельзя изменять. Сначала верни её в работу.")
          }
          serverTask = try await remote.createTask(id: pending.task.id, input: TaskInput(pending.task))
        }
      }
      let targetParentID = TaskSyncMerge.merging(local: pending.task, base: pending.base, remote: serverTask).parentID
      if let targetParentID, serverTasks[targetParentID]?.completed == true,
        serverTask?.parentID != targetParentID {
        throw TrackerError.conflict("Завершённую задачу нельзя изменять. Сначала верни её в работу.")
      }
      if pending.isNew {
        serverTask = try await remote.createTask(id: pending.task.id, input: TaskInput(pending.task))
      }
      var desired = TaskSyncMerge.merging(local: pending.task, base: pending.base, remote: serverTask)
      if let completionRequested = pending.completionRequested {
        desired.completed = completionRequested
        desired.completedAt = completionRequested ? pending.task.completedAt : nil
        desired.recurrence?.completedAt = completionRequested
          ? pending.task.completedAt ?? pending.task.recurrence?.completedAt : nil
        if completionRequested { desired.recurrence?.skipped = false }
      }
      var input = TaskInput(desired)
      if !desired.completed { input = TaskDeadlineInheritance.resolving(input, in: archive!.snapshot) }
      if pending.inheritedTagsDisabled == true { input.inheritProjectTags = false }
      let completionAt = desired.completedAt ?? pending.recurrenceEventAt ?? pending.task.updatedAt
      var accepted: TaskRecord?
      if let current = serverTask, current.completed {
        if desired.completed {
          guard input == TaskInput(current) else {
            throw TrackerError.conflict("Завершённую задачу нельзя изменять. Сначала верни её в работу.")
          }
          accepted = current
        } else {
          let explicitlyReopened = pending.completionRequested == false
            || (pending.base?.completed == true && !pending.task.completed)
          guard explicitlyReopened else {
            throw TrackerError.conflict("Завершённую задачу нельзя изменять. Сначала верни её в работу.")
          }
          guard case .task(let reopened) = try await remote.apply(.completed(current.id, false, at: completionAt)) else {
            throw TrackerError.validation("Сервер не подтвердил статус задачи.")
          }
          if input == TaskInput(reopened) { accepted = reopened }
        }
      }
      if accepted == nil {
        guard case .task(let saved) = try await remote.apply(.task(pending.task.id, input)) else {
          throw TrackerError.validation("Сервер вернул неожиданный ответ при сохранении задачи.")
        }
        accepted = saved
      }
      guard var saved = accepted else {
        throw TrackerError.validation("Сервер вернул неожиданный ответ при сохранении задачи.")
      }
      if saved.completed != desired.completed {
        guard case .task(let completed) = try await remote.apply(.completed(saved.id, desired.completed, at: completionAt)) else {
          throw TrackerError.validation("Сервер не подтвердил статус задачи.")
        }
        saved = completed
      }
      if let action = pending.recurrenceAction {
        result = try await remote.apply(.recurrenceAction(pending.task.id, action, at: pending.recurrenceEventAt ?? pending.task.updatedAt))
      } else { result = .task(saved) }
    }
    if case .task(let task) = result { serverTasks[task.id] = task }
    var next = archive!
    if let index = next.pending.firstIndex(where: { $0.task.id == pending.task.id }) {
      if next.pending[index].version == pending.version { next.pending.remove(at: index) }
      else { next.pending[index].isNew = false }
    }
    next.snapshot.receive(result)
    overlayPending(&next)
    try save(next)
  }
  private func updateImportedNote(_ change: Change, snapshot: Snapshot) throws -> ChangeResult? {
    var next = archive!
    switch change {
    case .comment(let id?, let taskID, let text, let images):
      guard let index = next.pendingImportNotes?.firstIndex(where: { $0.comment.id == id && $0.deleted != true }),
        var note = next.pendingImportNotes?[index] else { return nil }
      guard note.comment.taskID == taskID, snapshot.tasks.contains(where: { $0.id == taskID }) else {
        throw TrackerError.notFound
      }
      let attachments = images ?? note.comment.images
      guard text.unicodeScalars.count <= 20_000,
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty else {
        throw TrackerError.validation("Добавь текст или файл. В заметке — до 20000 символов и 5 вложений.")
      }
      try NoteAttachmentRules.validate(attachments)
      for attachment in attachments where attachment.data != nil {
        guard attachment.byteSize <= NoteAttachmentRules.maxBytes,
          attachment.data?.count == attachment.byteSize else {
          throw TrackerError.validation("Размер одного файла — до 5 МБ.")
        }
      }
      note.comment.text = text; note.comment.images = attachments; note.comment.updatedAt = .now
      note.version = UUID()
      next.pendingImportNotes?[index] = note
      next.snapshot.receive(.comment(note.comment))
      try save(next)
      return .comment(note.comment)
    case .deleteComment(let id):
      guard let index = next.pendingImportNotes?.firstIndex(where: { $0.comment.id == id }),
        var note = next.pendingImportNotes?[index] else { return nil }
      note.deleted = true; note.version = UUID()
      // A sent POST may still complete. Keep its identity until it can be removed remotely.
      if note.serverID == nil && note.sentText == nil { next.pendingImportNotes?.remove(at: index) }
      else { next.pendingImportNotes?[index] = note }
      next.snapshot.comments.removeAll { $0.id == id || $0.id == note.serverID }
      try save(next)
      return .deleted(.comment, id)
    default: return nil
    }
  }
  private func sendImportedNote(_ pending: ScriptPendingNote, knownComments: [CommentRecord]) async throws {
    let local = pending.comment
    guard archive?.snapshot.tasks.contains(where: { $0.id == local.taskID }) == true else {
      var next = archive!
      next.pendingImportNotes?.removeAll { $0.comment.id == local.id }
      try save(next)
      return
    }
    guard let current = archive?.pendingImportNotes?.first(where: { $0.comment.id == local.id }),
      current.version == pending.version else { return }
    let existing = pending.serverID.flatMap { id in knownComments.first { $0.id == id } }
      ?? knownComments.first { $0.taskID == local.taskID && $0.text == (pending.sentText ?? local.text) }
    let serverID = pending.serverID ?? existing?.id
    if let serverID, pending.serverID != serverID {
      var next = archive!
      guard let index = next.pendingImportNotes?.firstIndex(where: { $0.comment.id == local.id }) else { return }
      next.pendingImportNotes?[index].serverID = serverID
      try save(next)
    }
    if pending.deleted == true {
      guard let serverID else {
        // A timed-out POST can become visible in a later snapshot; retain the local tombstone.
        return
      }
      do { _ = try await remote.apply(.deleteComment(serverID)) }
      catch {
        guard let tracker = error as? TrackerError, case .notFound = tracker else { throw error }
      }
      var next = archive!
      guard let index = next.pendingImportNotes?.firstIndex(where: { $0.comment.id == local.id }) else { return }
      if next.pendingImportNotes?[index].deleted == true {
        next.pendingImportNotes?.remove(at: index)
        next.snapshot.comments.removeAll { $0.id == local.id || $0.id == serverID }
      } else {
        // Undo arrived during DELETE. Re-create the desired note on the next pass.
        next.pendingImportNotes?[index].serverID = nil
        next.pendingImportNotes?[index].sentText = nil
      }
      overlayPending(&next)
      try save(next)
      return
    }
    let saved: CommentRecord
    if let existing, existing.text == local.text, existing.images.map(\.id) == local.images.map(\.id) {
      saved = existing
    } else {
      if serverID == nil {
        // Persist the original body before POST so an unknown ACK can be recovered after local edits.
        var next = archive!
        guard let index = next.pendingImportNotes?.firstIndex(where: { $0.comment.id == local.id }) else { return }
        next.pendingImportNotes?[index].sentText = local.text
        try save(next)
      }
      guard case .comment(let value) = try await remote.apply(.comment(serverID, taskID: local.taskID,
        text: local.text, images: local.images)) else {
        throw TrackerError.validation("Сервер не подтвердил сохранение заметки импортированной задачи.")
      }
      saved = value
    }
    guard saved.taskID == local.taskID else {
      throw TrackerError.validation("Сервер не подтвердил заметку импортированной задачи.")
    }
    var next = archive!
    guard let index = next.pendingImportNotes?.firstIndex(where: { $0.comment.id == local.id }),
      var latest = next.pendingImportNotes?[index] else { return }
    if latest.version == pending.version && latest.deleted != true {
      next.pendingImportNotes?.remove(at: index)
      next.snapshot.comments.removeAll { $0.id == local.id }
      next.snapshot.receive(.comment(saved))
    } else {
      latest.serverID = saved.id
      latest.comment.images = latest.comment.images.map { image in
        saved.images.first(where: { $0.id == image.id }) ?? image
      }
      next.pendingImportNotes?[index] = latest
      next.snapshot.comments.removeAll { $0.id == saved.id }
    }
    overlayPending(&next)
    try save(next)
  }
  public func saveTaskOrder(_ ids: [UUID], initializeOnly: Bool) async throws -> TaskOrder {
    guard let snapshot = try restore() else {
      throw TrackerError.validation("Сначала подключись к серверу, чтобы загрузить задачи.")
    }
    let available = Set(snapshot.tasks.map(\.id))
    guard Set(ids).count == ids.count, Set(ids).isSubset(of: available) else {
      throw TrackerError.validation("Не удалось сохранить порядок. Обнови список задач.")
    }
    var next = archive!
    if initializeOnly, let order = snapshot.taskOrder, order.revision > 0 { return order }
    let current = TaskOrdering.orderedIDs(snapshot.tasks, stored: snapshot.taskOrder?.taskIDs ?? [])
    let result = TaskOrder(taskIDs: TaskOrdering.merging(ids, into: current), revision: snapshot.taskOrder?.revision ?? 0)
    let selected = Set(next.pendingTaskOrder?.taskIDs ?? []).union(ids)
    let pendingIDs = result.taskIDs.filter { selected.contains($0) }
    let initial = initializeOnly && (next.pendingTaskOrder?.initializeOnly ?? true)
    next.pendingTaskOrder = PendingTaskOrder(taskIDs: pendingIDs, initializeOnly: initial)
    next.snapshot.taskOrder = result
    try save(next)
    return result
  }
  private func seedTaskOrder(_ value: inout Archive) {
    guard value.pendingTaskOrder == nil, value.snapshot.taskOrder?.revision == 0,
      let orderSpace, TaskOrderPreferences.hasSavedOrder(space: orderSpace, userID: value.snapshot.user.id) else { return }
    let ids = TaskOrderPreferences.orderedIDs(value.snapshot.tasks, space: orderSpace, userID: value.snapshot.user.id)
    value.pendingTaskOrder = PendingTaskOrder(taskIDs: ids, initializeOnly: true)
  }
  private func sendTaskOrder(_ pending: PendingTaskOrder) async throws {
    guard let remote = remote as? any TaskOrderRepository, let snapshot = archive?.snapshot else {
      throw RequestFailure.unsupportedAction
    }
    let available = Set(snapshot.tasks.map(\.id))
    let ids = pending.taskIDs.filter { available.contains($0) }
    let result = try await remote.saveTaskOrder(ids, initializeOnly: pending.initializeOnly)
    var next = archive!
    if next.pendingTaskOrder?.version == pending.version { next.pendingTaskOrder = nil }
    next.snapshot.taskOrder = result
    overlayPending(&next)
    try save(next)
  }
  private func overlayPending(_ value: inout Archive) {
    for pending in value.pending {
      value.snapshot.receive(pending.deleted ? .deleted(.task, pending.task.id) : .task(pending.task))
      if !pending.deleted {
        for comment in pending.restoredComments ?? [] { value.snapshot.receive(.comment(comment)) }
      }
    }
    for pending in value.pendingImportNotes ?? [] {
      value.snapshot.comments.removeAll {
        $0.id == pending.comment.id || $0.id == pending.serverID
          || (pending.sentText != nil && $0.taskID == pending.comment.taskID && $0.text == pending.sentText)
      }
      if pending.deleted != true, value.snapshot.tasks.contains(where: { $0.id == pending.comment.taskID }) {
        value.snapshot.comments.append(pending.comment)
      }
    }
    TaskDeadlineInheritance.refresh(&value.snapshot.tasks, timeZone: value.snapshot.user.timeZone)
    for index in value.pending.indices where !value.pending[index].deleted {
      guard let normalized = value.snapshot.tasks.first(where: { $0.id == value.pending[index].task.id }) else { continue }
      if value.pending[index].task.deadlineDate != normalized.deadlineDate || value.pending[index].task.deadlineAt != normalized.deadlineAt {
        value.pending[index].task.deadlineDate = normalized.deadlineDate
        value.pending[index].task.deadlineAt = normalized.deadlineAt
        value.pending[index].task.reminderMode = normalized.reminderMode
        value.pending[index].version = UUID()
      }
    }
    if let order = value.snapshot.taskOrder {
      let current = TaskOrdering.orderedIDs(value.snapshot.tasks, stored: order.taskIDs)
      let available = Set(current)
      let selected = value.pendingTaskOrder?.taskIDs.filter { available.contains($0) } ?? []
      value.snapshot.taskOrder = TaskOrder(taskIDs: TaskOrdering.merging(selected, into: current), revision: order.revision)
    }
  }
  private func save(_ value: Archive) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONCodec.encoder().encode(value).write(to: file, options: .atomic)
    archive = value
  }
}
