import Foundation

public struct CustomScriptDefinition: Codable, Hashable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var code: String
  public var configJSON: String
  public var enabled: Bool
  public var listID: UUID?
  public var projectID: UUID?
  public var tagIDs: [UUID]
  public init(id: UUID = UUID(), name: String = "Кастомный скрипт", code: String = "",
    configJSON: String = "{}", enabled: Bool = true, listID: UUID? = nil, projectID: UUID? = nil, tagIDs: [UUID] = []) {
    self.id = id; self.name = name; self.code = code; self.configJSON = configJSON
    self.enabled = enabled; self.listID = listID; self.projectID = projectID; self.tagIDs = tagIDs
  }
}

public struct ScriptExecutionLog: Codable, Hashable, Identifiable, Sendable {
  public var id: UUID
  public var timestamp: Date
  public var level: String
  public var message: String
  public var httpStatus: Int?
  public init(id: UUID = UUID(), timestamp: Date = .now, level: String = "info", message: String, httpStatus: Int? = nil) {
    self.id = id; self.timestamp = timestamp; self.level = level; self.message = message; self.httpStatus = httpStatus
  }
}
public struct ScriptExecutionOutcome: Sendable {
  public let json: String
  public let logs: [ScriptExecutionLog]
  public let httpStatus: Int?
  public init(json: String, logs: [ScriptExecutionLog], httpStatus: Int?) {
    self.json = json; self.logs = logs; self.httpStatus = httpStatus
  }
}
public struct ScriptExecutionFailure: LocalizedError, Sendable {
  public let message: String
  public let logs: [ScriptExecutionLog]
  public let httpStatus: Int?
  public var errorDescription: String? { message }
  public init(message: String, logs: [ScriptExecutionLog] = [], httpStatus: Int? = nil) {
    self.message = message; self.logs = logs; self.httpStatus = httpStatus
  }
}
