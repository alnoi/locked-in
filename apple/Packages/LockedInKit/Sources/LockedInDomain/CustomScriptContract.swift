import CoreFoundation
import Foundation

/// JSON-only values cross the local script boundary; application objects never do.
public indirect enum ScriptJSONValue: Codable, Hashable, Sendable {
  case object([String: ScriptJSONValue])
  case array([ScriptJSONValue])
  case string(String)
  case number(Double)
  case bool(Bool)
  case null

  public init(from decoder: Decoder) throws {
    let value = try decoder.singleValueContainer()
    if value.decodeNil() { self = .null }
    else if let result = try? value.decode(Bool.self) { self = .bool(result) }
    else if let result = try? value.decode(String.self) { self = .string(result) }
    else if let result = try? value.decode(Double.self), result.isFinite { self = .number(result) }
    else if let result = try? value.decode([String: ScriptJSONValue].self) { self = .object(result) }
    else if let result = try? value.decode([ScriptJSONValue].self) { self = .array(result) }
    else { throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid JSON value") }
  }
  public func encode(to encoder: Encoder) throws {
    var value = encoder.singleValueContainer()
    switch self {
    case .object(let result): try value.encode(result)
    case .array(let result): try value.encode(result)
    case .string(let result): try value.encode(result)
    case .number(let result): try value.encode(result)
    case .bool(let result): try value.encode(result)
    case .null: try value.encodeNil()
    }
  }
  public static func parse(json: String) throws -> ScriptJSONValue {
    try JSONDecoder().decode(Self.self, from: Data(json.utf8))
  }
  public func jsonData() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }
  public func jsonString() throws -> String { String(decoding: try jsonData(), as: UTF8.self) }
  public var objectValue: [String: ScriptJSONValue]? {
    if case .object(let value) = self { return value }; return nil
  }
}

public struct ScriptImportTask: Codable, Hashable, Sendable {
  public var externalId: String
  public var title: String
  public var urls: [String]
  public var notes: String?
  public var deadlineDate: String?
  public var deadlineAt: Date?
  public var plannedDate: String?
  public var plannedAt: Date?
  public var durationMinutes: Int?
  public init(externalId: String, title: String, urls: [String] = [], notes: String? = nil,
    deadlineDate: String? = nil, deadlineAt: Date? = nil, plannedDate: String? = nil,
    plannedAt: Date? = nil, durationMinutes: Int? = nil) {
    self.externalId = externalId; self.title = title; self.urls = urls; self.notes = notes
    self.deadlineDate = deadlineDate; self.deadlineAt = deadlineAt
    self.plannedDate = plannedDate; self.plannedAt = plannedAt; self.durationMinutes = durationMinutes
  }
}

public struct ScriptImportResult: Codable, Hashable, Sendable {
  public var version: Int
  public var tasks: [ScriptImportTask]
  public var state: ScriptJSONValue?
  public init(version: Int = 1, tasks: [ScriptImportTask], state: ScriptJSONValue? = nil) {
    self.version = version; self.tasks = tasks; self.state = state
  }
}

public struct ScriptImportValidationError: LocalizedError, Hashable, Sendable {
  public var path: String
  public var message: String
  public init(path: String, message: String) { self.path = path; self.message = message }
  public var errorDescription: String? { path.isEmpty ? message : path + ": " + message }
}

/// Validates the complete batch before any task, import ledger or cursor is written.
public enum ScriptImportValidator {
  public static let maxTasks = 500
  public static let maxResultBytes = 2 * 1024 * 1024
  public static let maxStateBytes = 32 * 1024
  private static let taskKeys: Set<String> = ["externalId", "title", "urls", "notes", "deadlineDate", "deadlineAt", "plannedDate", "plannedAt", "durationMinutes"]

  public static func validate(json: String) throws -> ScriptImportResult {
    let data = Data(json.utf8)
    guard data.count <= maxResultBytes else { throw failure("", "Результат превышает 2 МиБ.") }
    let parsed: Any
    do { parsed = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) }
    catch { throw failure("", "Скрипт должен вернуть JSON-совместимый объект.") }
    let root = try object(parsed, path: "")
    try knownKeys(root, allowed: ["version", "tasks", "state"], path: "")
    guard try integer(root["version"], path: "version", minimum: 1, maximum: 1) == 1 else {
      throw failure("version", "Поддерживается версия 1.")
    }
    guard let rawTasks = root["tasks"] as? [Any] else { throw failure("tasks", "Обязательный массив задач.") }
    guard rawTasks.count <= maxTasks else { throw failure("tasks", "Не более 500 задач за запуск.") }
    var ids = Set<String>()
    var tasks: [ScriptImportTask] = []
    for (index, raw) in rawTasks.enumerated() {
      let path = "tasks[\(index)]"
      let value = try object(raw, path: path)
      try knownKeys(value, allowed: taskKeys, path: path)
      let id = try requiredString(value["externalId"], path: path + ".externalId", maximum: 256)
      guard ids.insert(id).inserted else { throw failure(path + ".externalId", "Идентификатор повторяется внутри результата.") }
      let title = try requiredString(value["title"], path: path + ".title", maximum: 300)
      var urls: [String] = []
      if let rawURLs = nonNull(value["urls"]) {
        guard let array = rawURLs as? [Any], array.count <= 10 else {
          throw failure(path + ".urls", "Ожидается массив не более чем из 10 ссылок.")
        }
        for (index, rawURL) in array.enumerated() {
          let field = path + ".urls[\(index)]"
          let text = try requiredString(rawURL, path: field, maximum: 2048)
          guard let url = URLComponents(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
            let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
            url.url != nil, !text.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains($0) }) else {
            throw failure(field, "Ожидается корректная ссылка HTTP или HTTPS без логина и пароля.")
          }
          urls.append(text)
        }
      }
      let notes = try optionalString(value["notes"], path: path + ".notes", maximum: 20_000)
      let deadlineDate = try dateOnly(value["deadlineDate"], path: path + ".deadlineDate")
      let deadlineAt = try instant(value["deadlineAt"], path: path + ".deadlineAt")
      let plannedDate = try dateOnly(value["plannedDate"], path: path + ".plannedDate")
      let plannedAt = try instant(value["plannedAt"], path: path + ".plannedAt")
      guard deadlineDate == nil || deadlineAt == nil else {
        throw failure(path, "Укажи только deadlineDate или deadlineAt.")
      }
      guard plannedDate == nil || plannedAt == nil else {
        throw failure(path, "Укажи только plannedDate или plannedAt.")
      }
      let duration = try nonNull(value["durationMinutes"]).map {
        try integer($0, path: path + ".durationMinutes", minimum: 1, maximum: 525_600)
      } ?? (plannedAt == nil ? nil : 60)
      tasks.append(ScriptImportTask(externalId: id, title: title, urls: urls, notes: notes,
        deadlineDate: deadlineDate, deadlineAt: deadlineAt, plannedDate: plannedDate,
        plannedAt: plannedAt, durationMinutes: duration))
    }
    var state: ScriptJSONValue?
    if let raw = nonNull(root["state"]) {
      _ = try object(raw, path: "state")
      let encoded = try JSONSerialization.data(withJSONObject: raw, options: [.sortedKeys])
      guard encoded.count <= maxStateBytes else { throw failure("state", "Состояние превышает 32 КиБ.") }
      state = try JSONDecoder().decode(ScriptJSONValue.self, from: encoded)
    }
    return ScriptImportResult(tasks: tasks, state: state)
  }

  private static func failure(_ path: String, _ message: String) -> ScriptImportValidationError {
    ScriptImportValidationError(path: path, message: message)
  }
  private static func nonNull(_ value: Any?) -> Any? { value is NSNull ? nil : value }
  private static func object(_ value: Any, path: String) throws -> [String: Any] {
    guard let value = value as? [String: Any] else { throw failure(path, "Ожидается объект.") }; return value
  }
  private static func knownKeys(_ value: [String: Any], allowed: Set<String>, path: String) throws {
    if let key = value.keys.filter({ !allowed.contains($0) }).sorted().first {
      throw failure(path.isEmpty ? String(key.prefix(64)) : path + "." + String(key.prefix(64)), "Неизвестное поле.")
    }
  }
  private static func requiredString(_ value: Any?, path: String, maximum: Int) throws -> String {
    guard let text = value as? String else { throw failure(path, "Обязательная непустая строка.") }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= maximum else {
      throw failure(path, "Ожидается непустая строка длиной до \(maximum) символов.")
    }
    return trimmed
  }
  private static func optionalString(_ value: Any?, path: String, maximum: Int) throws -> String? {
    guard let value = nonNull(value) else { return nil }
    guard let text = value as? String, text.unicodeScalars.count <= maximum else {
      throw failure(path, "Ожидается строка длиной до \(maximum) символов.")
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
  }
  private static func integer(_ value: Any?, path: String, minimum: Int, maximum: Int) throws -> Int {
    guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
      value.doubleValue.isFinite, value.doubleValue.rounded(.towardZero) == value.doubleValue,
      value.doubleValue >= Double(minimum), value.doubleValue <= Double(maximum) else {
      throw failure(path, "Ожидается целое число от \(minimum) до \(maximum).")
    }
    return value.intValue
  }
  private static func dateOnly(_ value: Any?, path: String) throws -> String? {
    guard let value = nonNull(value) else { return nil }
    guard let text = value as? String,
      text.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil,
      isCalendarDate(text) else { throw failure(path, "Ожидается реальная дата YYYY-MM-DD.") }
    return text
  }
  private static func isCalendarDate(_ text: String) -> Bool {
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...9999).contains(parts[0]), (1...12).contains(parts[1]),
      (1...31).contains(parts[2]) else { return false }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return false }
    let result = calendar.dateComponents([.year, .month, .day], from: date)
    return result.year == parts[0] && result.month == parts[1] && result.day == parts[2]
  }
  private static func instant(_ value: Any?, path: String) throws -> Date? {
    guard let value = nonNull(value) else { return nil }
    guard let text = value as? String,
      text.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,9})?(Z|[+-][0-9]{2}:[0-9]{2})$"#, options: .regularExpression) != nil,
      isCalendarDate(String(text.prefix(10))) else {
      throw failure(path, "Ожидается дата и время RFC3339 с Z или явным смещением.")
    }
    let clock = text.dropFirst(11).prefix(8).split(separator: ":").compactMap { Int($0) }
    guard clock.count == 3, clock[0] < 24, clock[1] < 60, clock[2] < 60 else {
      throw failure(path, "Некорректное время.")
    }
    if !text.hasSuffix("Z") {
      let offset = text.suffix(5).split(separator: ":").compactMap { Int($0) }
      guard offset.count == 2, offset[0] < 24, offset[1] < 60 else {
        throw failure(path, "Некорректное смещение часового пояса.")
      }
    }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = text.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
    guard let date = formatter.date(from: text) else { throw failure(path, "Некорректная дата и время.") }
    return date
  }
}
