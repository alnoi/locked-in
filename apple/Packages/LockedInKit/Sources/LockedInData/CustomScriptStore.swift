import Foundation
import CryptoKit
import Security
import LockedInDomain

public enum CustomScriptStore {
  private static let service = "com.alan.planner.custom-scripts"
  private static func key(_ scope: String) -> String {
    SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
  }
  private static func folder(_ scope: String) throws -> URL {
    let url = ConnectionSettings.supportDirectory.appendingPathComponent("custom-scripts", isDirectory: true)
      .appendingPathComponent(key(scope), isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    var excluded = url
    var values = URLResourceValues(); values.isExcludedFromBackup = true
    try? excluded.setResourceValues(values)
    return url
  }
  public static func load(scope: String) throws -> [CustomScriptDefinition] {
    let file = try folder(scope).appendingPathComponent("scripts.json")
    guard FileManager.default.fileExists(atPath: file.path) else { return [] }
    do { return try JSONCodec.decoder().decode([CustomScriptDefinition].self, from: Data(contentsOf: file)) }
    catch { throw TrackerError.validation("Не удалось прочитать локальные скрипты. Проверь файл настроек расширений.") }
  }
  public static func save(_ definitions: [CustomScriptDefinition], scope: String) throws {
    guard Set(definitions.map(\.id)).count == definitions.count else {
      throw TrackerError.validation("Идентификаторы локальных скриптов должны различаться.")
    }
    let file = try folder(scope).appendingPathComponent("scripts.json")
    do {
      try JSONCodec.encoder().encode(definitions).write(to: file, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    } catch { throw TrackerError.validation("Не удалось сохранить локальные скрипты на устройстве.") }
  }
  private static func query(id: UUID, scope: String) -> [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service,
      kSecAttrAccount: key(scope) + ":" + id.uuidString]
  }
  public static func loadSecrets(id: UUID, scope: String) throws -> [String: String] {
    var q = query(id: id, scope: scope); q[kSecReturnData] = true; q[kSecMatchLimit] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &result)
    if status == errSecItemNotFound { return [:] }
    guard status == errSecSuccess, let data = result as? Data else { throw keychainError }
    do { return try JSONDecoder().decode([String: String].self, from: data) }
    catch { throw keychainError }
  }
  public static func saveSecrets(_ secrets: [String: String], id: UUID, scope: String) throws {
    let data = try JSONEncoder().encode(secrets)
    guard data.count <= 32 * 1024 else { throw TrackerError.validation("Секреты скрипта должны занимать не больше 32 КиБ.") }
    let q = query(id: id, scope: scope)
    let status = SecItemUpdate(q as CFDictionary, [kSecValueData: data] as CFDictionary)
    if status == errSecItemNotFound {
      var inserted = q; inserted[kSecValueData] = data
      #if os(macOS)
      var application: SecTrustedApplication?
      guard let path = Bundle.main.executableURL?.path,
        SecTrustedApplicationCreateFromPath(path, &application) == errSecSuccess,
        let application else { throw keychainError }
      var access: SecAccess?
      guard SecAccessCreate("TrackIt script secrets" as CFString, [application] as CFArray, &access) == errSecSuccess,
        let access else { throw keychainError }
      inserted[kSecAttrAccess] = access
      #else
      inserted[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      #endif
      guard SecItemAdd(inserted as CFDictionary, nil) == errSecSuccess else { throw keychainError }
    } else if status != errSecSuccess { throw keychainError }
  }
  public static func deleteSecrets(id: UUID, scope: String) throws {
    let status = SecItemDelete(query(id: id, scope: scope) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw keychainError }
  }
  private static var keychainError: TrackerError {
    .validation("Не удалось открыть защищённое хранилище секретов скрипта.")
  }
}
