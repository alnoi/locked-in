import Foundation
import LockedInData
import LockedInDomain
import SwiftUI

extension AppModel {
  var customScriptScopeKey: String { settings.identity + ":" + snapshot.user.id.uuidString }

  func loadCustomScripts() {
    guard hasLoaded, !needsAuthentication else { return }
    let scope = customScriptScopeKey
    guard loadedCustomScriptScope != scope else { return }
    customScripts = []; customScriptRuns = []; customScriptToast = nil
    do {
      customScripts = try CustomScriptStore.load(scope: scope)
      customScriptRuns = (try? CustomScriptRunStore.load(scope: scope)) ?? []
      customScriptsLoadError = nil
      loadedCustomScriptScope = scope
    } catch { customScriptsLoadError = UserFacingErrors.message(error) }
  }

  func saveCustomScript(_ definition: CustomScriptDefinition, secrets: [String: String]) throws {
    loadCustomScripts()
    guard loadedCustomScriptScope == customScriptScopeKey, customScriptsLoadError == nil else {
      throw TrackerError.validation(customScriptsLoadError ?? "Сначала открой своё пространство.")
    }
    guard !runningScriptIDs.contains(definition.id) else {
      throw TrackerError.conflict("Дождись завершения запуска скрипта.")
    }
    try validateCustomScript(definition)
    let scope = customScriptScopeKey
    let previousSecrets = try CustomScriptStore.loadSecrets(id: definition.id, scope: scope)
    var updated = customScripts
    updated.removeAll { $0.id == definition.id }; updated.append(definition)
    try CustomScriptStore.saveSecrets(secrets, id: definition.id, scope: scope)
    do { try CustomScriptStore.save(updated, scope: scope) }
    catch {
      try? CustomScriptStore.saveSecrets(previousSecrets, id: definition.id, scope: scope)
      throw error
    }
    customScripts = updated
  }

  func deleteCustomScript(_ id: UUID) throws {
    loadCustomScripts()
    guard !runningScriptIDs.contains(id), loadedCustomScriptScope == customScriptScopeKey else {
      throw TrackerError.conflict("Дождись завершения запуска скрипта.")
    }
    let updated = customScripts.filter { $0.id != id }
    // Keep the import ledger so deleting an extension cannot resurrect completed tasks.
    try CustomScriptStore.save(updated, scope: customScriptScopeKey)
    customScripts = updated
    try CustomScriptStore.deleteSecrets(id: id, scope: customScriptScopeKey)
  }

  func validateCustomScript(_ definition: CustomScriptDefinition) throws {
    guard !definition.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      definition.name.unicodeScalars.count <= 100 else {
      throw TrackerError.validation("Название скрипта должно содержать от 1 до 100 символов.")
    }
    guard !definition.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      definition.code.utf8.count <= 256 * 1024 else {
      throw TrackerError.validation("Код скрипта обязателен и должен занимать не больше 256 КиБ.")
    }
    guard definition.configJSON.utf8.count <= 32 * 1024,
      let config = try? ScriptJSONValue.parse(json: definition.configJSON), config.objectValue != nil else {
      throw TrackerError.validation("Настройки должны быть JSON-объектом размером не больше 32 КиБ.")
    }
  }

  @discardableResult
  func runCustomScript(_ definition: CustomScriptDefinition, preview: Bool = false,
    secretsOverride: [String: String]? = nil) async -> CustomScriptRunReport? {
    guard runningScriptIDs.isEmpty, hasLoaded, !needsAuthentication else { return nil }
    let scope = customScriptScopeKey
    let sourceRepository = repository
    let started = Date.now
    runningScriptIDs.insert(definition.id)
    customScriptRunningName = definition.name
    customScriptRunningScope = scope
    customScriptToast = nil
    defer {
      runningScriptIDs.remove(definition.id)
      customScriptRunningName = nil; customScriptRunningScope = nil
    }
    var logs: [ScriptExecutionLog] = [.init(message: preview ? "Проверка скрипта без импорта." : "Ручной запуск скрипта.")]
    var status: Int?
    var created = 0, skipped = 0
    var titles: [String] = []
    let succeeded: Bool
    let summary: String
    do {
      try validateCustomScript(definition)
      guard let importer = sourceRepository as? any CustomScriptImportRepository else {
        throw TrackerError.validation("Импорт недоступен для текущего хранилища.")
      }
      let state = try await importer.scriptState(integrationID: definition.id)
      let secrets = try secretsOverride ?? CustomScriptStore.loadSecrets(id: definition.id, scope: scope)
      let output = try await customScriptExecutor.run(definition: definition, state: state, secrets: secrets)
      logs += output.logs; status = output.httpStatus
      let batch = try ScriptImportValidator.validate(json: output.json)
      logs.append(.init(message: "Формат проверен. Получено задач: \(batch.tasks.count)."))
      guard customScriptScopeKey == scope, !needsAuthentication else {
        throw TrackerError.conflict("Запуск отменён: текущее пространство изменилось.")
      }
      if !preview {
        guard customScripts.first(where: { $0.id == definition.id }) == definition else {
          throw TrackerError.conflict("Настройки скрипта изменились. Запусти его заново.")
        }
      }
      let receipt: ScriptImportReceipt
      if preview {
        receipt = try await importer.previewScript(batch, integrationID: definition.id,
          listID: definition.listID, projectID: definition.projectID, tagIDs: definition.tagIDs)
        titles = batch.tasks.map(\.title)
      } else {
        receipt = try await importCustomScriptBatch(batch, definition: definition, scope: scope)
      }
      created = receipt.created; skipped = receipt.skipped
      summary = preview ? "Проверено: новых \(created), уже импортировано \(skipped)."
        : "Добавлено \(created) · Уже импортировано \(skipped)"
      logs.append(.init(message: preview ? "Задачи и состояние не изменены." : "Задачи, реестр импорта и состояние сохранены на устройстве."))
      succeeded = true
    } catch {
      if let failure = error as? ScriptExecutionFailure {
        logs += failure.logs; status = failure.httpStatus
        summary = failure.message
      } else if let validation = error as? ScriptImportValidationError {
        summary = "Результат отклонён: " + validation.localizedDescription
      } else { summary = UserFacingErrors.message(error) }
      logs.append(.init(level: "error", message: summary))
      succeeded = false
    }
    var report = CustomScriptRunReport(scriptID: definition.id, scriptName: definition.name,
      startedAt: started, finishedAt: .now, success: succeeded, message: summary, httpStatus: status,
      created: created, skipped: skipped, preview: preview, logs: logs, previewTasks: titles)
    var history = customScriptScopeKey == scope ? customScriptRuns : ((try? CustomScriptRunStore.load(scope: scope)) ?? [])
    history.insert(report, at: 0); history = Array(history.prefix(20))
    do { try CustomScriptRunStore.save(history, scope: scope) }
    catch {
      report.logs.append(.init(level: "warning", message: "Не удалось сохранить журнал на устройстве."))
      history[0] = report
    }
    if customScriptScopeKey == scope, !needsAuthentication {
      customScriptRuns = history
      withAnimation(.easeOut(duration: 0.18)) { customScriptToast = report }
      Task { @MainActor [weak self, reportID = report.id] in
        do { try await Task.sleep(for: .seconds(5)) }
        catch { return }
        guard let self, self.customScriptToast?.id == reportID else { return }
        withAnimation(.easeOut(duration: 0.18)) { self.customScriptToast = nil }
      }
    }
    return report
  }

  func refreshAll() async {
    guard !isRefreshingAll, runningScriptIDs.isEmpty else { return }
    isRefreshingAll = true
    defer { isRefreshingAll = false }
    loadCustomScripts()
    let scope = customScriptScopeKey
    let definitions = customScripts.filter(\.enabled)
    // Corporate VPN access is independent of the TrackIt API connection.
    async let remoteRefresh: Void = refresh()
    #if os(macOS)
    for definition in definitions {
      guard customScriptScopeKey == scope, !needsAuthentication else { break }
      await runCustomScript(definition)
    }
    #endif
    await remoteRefresh
  }
}
