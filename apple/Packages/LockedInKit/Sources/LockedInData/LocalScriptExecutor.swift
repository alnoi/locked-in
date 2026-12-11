import Foundation
import LockedInDomain
#if os(macOS)
import Darwin
#endif

public actor LocalScriptExecutor {
  private var running = false
  public init() {}
  public func run(definition: CustomScriptDefinition, state: ScriptJSONValue, secrets: [String: String]) async throws -> ScriptExecutionOutcome {
    #if os(macOS)
    guard !running else { throw ScriptExecutionFailure(message: "Скрипт уже выполняется.") }
    guard definition.code.utf8.count <= 256 * 1024 else { throw ScriptExecutionFailure(message: "Код скрипта должен занимать не больше 256 КиБ.") }
    do {
      let config = try ScriptJSONValue.parse(json: definition.configJSON)
      guard config.objectValue != nil, state.objectValue != nil,
        definition.configJSON.utf8.count <= 32 * 1024, try state.jsonData().count <= 32 * 1024 else {
        throw ScriptExecutionFailure(message: "Настройки и состояние должны быть JSON-объектами размером до 32 КиБ.")
      }
      guard try JSONEncoder().encode(secrets).count <= 32 * 1024 else {
        throw ScriptExecutionFailure(message: "Секреты скрипта должны занимать не больше 32 КиБ.")
      }
      let payload = ScriptRunnerPayload(code: definition.code, configJSON: definition.configJSON,
        stateJSON: try state.jsonString(), secrets: secrets)
      let input = try JSONEncoder().encode(payload)
      running = true; defer { running = false }
      let control = ScriptProcessControl()
      return try await withTaskCancellationHandler {
        try await Task.detached(priority: .userInitiated) { try Self.execute(input, control: control) }.value
      } onCancel: { control.stop(cancelled: true) }
    } catch let error as ScriptExecutionFailure { throw error }
    catch { throw ScriptExecutionFailure(message: "Проверь JSON настроек скрипта.") }
    #else
    throw ScriptExecutionFailure(message: "Ручной запуск скриптов пока доступен на Mac.")
    #endif
  }
  #if os(macOS)
  private nonisolated static func execute(_ input: Data, control: ScriptProcessControl) throws -> ScriptExecutionOutcome {
    guard let executable = Bundle.main.executableURL else { throw ScriptExecutionFailure(message: "Не удалось запустить локальный исполнитель.") }
    let process = Process(); process.executableURL = executable
    process.arguments = ["--trackit-script-runner"]
    process.environment = ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "TMPDIR": NSTemporaryDirectory()]
    let stdin = Pipe(), stdout = Pipe()
    process.standardInput = stdin; process.standardOutput = stdout; process.standardError = FileHandle.nullDevice
    control.attach(process)
    do { try process.run() } catch { throw ScriptExecutionFailure(message: "Не удалось запустить локальный исполнитель.") }
    control.started()
    let timeout = DispatchWorkItem { control.stop(timedOut: true) }
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 30, execute: timeout)
    defer { timeout.cancel(); if process.isRunning { control.stop(cancelled: true) } }
    do { try stdin.fileHandleForWriting.write(contentsOf: input); try stdin.fileHandleForWriting.close() }
    catch { control.stop(cancelled: true); throw ScriptExecutionFailure(message: "Не удалось передать данные локальному исполнителю.") }
    var data = Data()
    while let chunk = try? stdout.fileHandleForReading.read(upToCount: 8192), !chunk.isEmpty {
      if data.count + chunk.count <= 8 * 1024 * 1024 { data.append(chunk) }
      else { control.stop(); break }
    }
    process.waitUntilExit()
    var logs: [ScriptExecutionLog] = [], status: Int?, result: String?, failure: String?
    for line in data.split(separator: 10) {
      guard let event = try? JSONDecoder().decode(ScriptRunnerEvent.self, from: Data(line)) else { continue }
      if let log = event.log { logs.append(log); if let code = log.httpStatus { status = code } }
      if let json = event.json { result = json }
      if let message = event.error { failure = message }
    }
    if control.timedOut { failure = "Скрипт превысил лимит выполнения — 30 секунд." }
    else if control.cancelled { failure = "Запуск скрипта отменён." }
    else if process.terminationStatus == 124 && failure == nil { failure = "Скрипт превысил лимит памяти — 512 МиБ." }
    else if process.terminationStatus != 0 && failure == nil { failure = "Исполнитель остановлен: превышен лимит ресурсов или произошла ошибка скрипта." }
    if let failure { throw ScriptExecutionFailure(message: failure, logs: logs, httpStatus: status) }
    guard let result else { throw ScriptExecutionFailure(message: "Скрипт не вернул результат.", logs: logs, httpStatus: status) }
    return ScriptExecutionOutcome(json: result, logs: logs, httpStatus: status)
  }
  #endif
}

struct ScriptRunnerPayload: Codable {
  var code: String
  var configJSON: String
  var stateJSON: String
  var secrets: [String: String]
}
struct ScriptRunnerEvent: Codable {
  var log: ScriptExecutionLog?
  var json: String?
  var error: String?
}
#if os(macOS)
private final class ScriptProcessControl: @unchecked Sendable {
  private let lock = NSLock()
  private var process: Process?
  private var stopped = false
  private var didTimeout = false
  private var didCancel = false
  var timedOut: Bool { lock.lock(); defer { lock.unlock() }; return didTimeout }
  var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return didCancel }
  func attach(_ value: Process) { lock.lock(); process = value; lock.unlock() }
  func started() { lock.lock(); let stop = stopped; lock.unlock(); if stop { terminate() } }
  func stop(timedOut: Bool = false, cancelled: Bool = false) {
    lock.lock(); stopped = true; didTimeout = didTimeout || timedOut; didCancel = didCancel || cancelled; lock.unlock()
    terminate()
  }
  private func terminate() {
    lock.lock(); let value = process; lock.unlock()
    guard let value, value.isRunning else { return }
    value.terminate()
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
      if value.isRunning { kill(value.processIdentifier, SIGKILL) }
    }
  }
}
#endif
