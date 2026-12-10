import Foundation

public struct ProjectRecord: Identifiable, Equatable, Sendable {
  public var id: UUID
  public var title: String
  public var tagIDs: [UUID]
  public var deadlineDate: String?
  public var deadlineAt: Date?
  public var description: String?
  public var completed: Bool
  public var createdAt: Date
  public var updatedAt: Date

  init(_ record: TaskRecord) {
    id = record.id
    title = record.title
    tagIDs = record.tagIDs
    deadlineDate = record.deadlineDate
    deadlineAt = record.deadlineAt
    description = record.description
    completed = record.completed
    createdAt = record.createdAt
    updatedAt = record.updatedAt
  }
}

public struct ProjectInput: Equatable, Sendable {
  public var title: String
  public var tagIDs: [UUID]
  public var deadlineDate: String?
  public var deadlineAt: Date?
  public var description: String?
  public init(title: String = "", tagIDs: [UUID] = [], deadlineDate: String? = nil,
    deadlineAt: Date? = nil, description: String? = nil) {
    self.title = title
    self.tagIDs = tagIDs
    self.deadlineDate = deadlineDate
    self.deadlineAt = deadlineAt
    self.description = description
  }
  public init(_ project: ProjectRecord) {
    self.init(title: project.title, tagIDs: project.tagIDs, deadlineDate: project.deadlineDate,
      deadlineAt: project.deadlineAt, description: project.description)
  }
}
