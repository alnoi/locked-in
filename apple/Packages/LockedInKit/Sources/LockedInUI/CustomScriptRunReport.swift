import CryptoKit
import Foundation
import LockedInData

struct CustomScriptRunReport: Codable, Identifiable, Hashable {
  var id = UUID()
  var scriptID: UUID
  var scriptName: String
  var startedAt: Date
  var finishedAt: Date
  var success: Bool
  var message: String
  var httpStatus: Int?
  var created: Int
  var skipped: Int
  var preview: Bool
  var logs: [ScriptExecutionLog]
  var previewTasks: [String]
  var httpLabel: String { httpStatus.map { "HTTP \($0)" } ?? "Без HTTP-ответа" }
}

enum CustomScriptRunStore {
  private static func file(_ scope: String) throws -> URL {
    var directory = ConnectionSettings.supportDirectory.appendingPathComponent("custom-script-runs", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    var values = URLResourceValues(); values.isExcludedFromBackup = true
    try? directory.setResourceValues(values)
    let key = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
    return directory.appendingPathComponent(key + ".json")
  }
  static func load(scope: String) throws -> [CustomScriptRunReport] {
    let url = try file(scope)
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    return try JSONDecoder().decode([CustomScriptRunReport].self, from: Data(contentsOf: url))
  }
  static func save(_ reports: [CustomScriptRunReport], scope: String) throws {
    let url = try file(scope)
    try JSONEncoder().encode(Array(reports.prefix(20))).write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
}
