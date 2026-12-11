import CryptoKit
import Foundation
import LockedInDomain

public protocol CustomScriptImportRepository: Sendable {
  func scriptState(integrationID: UUID) async throws -> ScriptJSONValue
  func importScript(_ batch: ScriptImportResult, integrationID: UUID, listID: UUID?,
    projectID: UUID?, tagIDs: [UUID]) async throws -> ScriptImportReceipt
  func previewScript(_ batch: ScriptImportResult, integrationID: UUID, listID: UUID?,
    projectID: UUID?, tagIDs: [UUID]) async throws -> ScriptImportReceipt
}

public struct ScriptImportReceipt: Sendable {
  public var snapshot: Snapshot
  public var created: Int
  public var skipped: Int
  public var createdIDs: [UUID]
  public init(snapshot: Snapshot, created: Int, skipped: Int, createdIDs: [UUID]) {
    self.snapshot = snapshot; self.created = created; self.skipped = skipped; self.createdIDs = createdIDs
  }
}

struct ScriptImportLedger: Codable {
  var importedIDs: [String: UUID] = [:]
  var state: ScriptJSONValue = .object([:])
}

struct ScriptPendingNote: Codable {
  var comment: CommentRecord
  var version: UUID? = UUID()
  var serverID: UUID?
  var sentText: String?
  var deleted: Bool?
}

struct ScriptImportPlan {
  var tasks: [TaskRecord]
  var comments: [CommentRecord]
  var ledger: ScriptImportLedger
  var skipped: Int

  static func prepare(_ batch: ScriptImportResult, integrationID: UUID, listID: UUID?, projectID: UUID?,
    tagIDs: [UUID], snapshot: Snapshot, previous: ScriptImportLedger,
    deletedIDs: Set<UUID> = []) throws -> ScriptImportPlan {
    // Validate typed callers too: no mutation is allowed before the whole batch passes.
    let dates = batch.tasks.map { ($0.deadlineAt, $0.plannedAt) }
    let data = try JSONCodec.encoder().encode(batch)
    var checked = try ScriptImportValidator.validate(json: String(decoding: data, as: UTF8.self))
    // JSONCodec's persisted ISO8601 representation omits fractions; preserve validated instants.
    for index in checked.tasks.indices {
      checked.tasks[index].deadlineAt = dates[index].0
      checked.tasks[index].plannedAt = dates[index].1
    }
    let batch = checked
    if let listID, !snapshot.lists.contains(where: { $0.id == listID }) {
      throw TrackerError.validation("Выбранный список больше недоступен. Измени настройки скрипта.")
    }
    if let projectID, !TaskProjects.projects(in: snapshot.tasks).contains(where: { $0.id == projectID && !$0.completed }) {
      throw TrackerError.validation("Выбранный проект больше недоступен. Измени настройки скрипта.")
    }
    try TrackerRules.tags(tagIDs, in: snapshot)
    var ledger = previous
    var tasks: [TaskRecord] = []
    var comments: [CommentRecord] = []
    var skipped = 0
    let available = Set(snapshot.tasks.map(\.id)).union(deletedIDs)
    for (index, item) in batch.tasks.enumerated() {
      var input = TaskInput(title: item.title, description: item.urls.isEmpty ? nil : item.urls.joined(separator: "\n"),
        listID: listID, parentID: projectID, deadlineDate: item.deadlineDate, deadlineAt: item.deadlineAt,
        plannedAt: item.plannedAt, plannedDate: item.plannedDate, durationMinutes: item.durationMinutes,
        tagIDs: tagIDs, ownTagIDs: tagIDs)
      input = TaskTagInheritance.resolving(input, id: nil, in: snapshot)
      let inherited = TaskDeadlineInheritance.resolving(input, in: snapshot)
      if (item.deadlineDate != nil || item.deadlineAt != nil)
        && (inherited.deadlineDate != input.deadlineDate || inherited.deadlineAt != input.deadlineAt) {
        throw TrackerError.validation("tasks[\(index)]: дедлайн задачи не может быть позже дедлайна проекта.")
      }
      input = inherited
      try TrackerRules.validate(input, id: nil, in: snapshot)
      let id = ledger.importedIDs[item.externalId]
        ?? stableID(owner: snapshot.user.id, integration: integrationID, externalID: item.externalId)
      ledger.importedIDs[item.externalId] = id
      if previous.importedIDs[item.externalId] != nil || available.contains(id) {
        skipped += 1
        continue
      }
      let task = TaskRecord(id: id, input: input)
      tasks.append(task)
      if let notes = item.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        comments.append(CommentRecord(id: noteID(owner: snapshot.user.id, taskID: id),
          taskID: id, text: notes))
      }
    }
    if let state = batch.state { ledger.state = state }
    return ScriptImportPlan(tasks: tasks, comments: comments, ledger: ledger, skipped: skipped)
  }

  static func noteID(owner: UUID, taskID: UUID) -> UUID {
    stableID(owner: owner, integration: taskID, externalID: "notes")
  }

  private static func stableID(owner: UUID, integration: UUID, externalID: String) -> UUID {
    let key = "trackit.script-import.v1|\(owner.uuidString)|\(integration.uuidString)|\(externalID)"
    var bytes = Array(Insecure.SHA1.hash(data: Data(key.utf8)).prefix(16))
    bytes[6] = (bytes[6] & 0x0f) | 0x50
    bytes[8] = (bytes[8] & 0x3f) | 0x80
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
}
