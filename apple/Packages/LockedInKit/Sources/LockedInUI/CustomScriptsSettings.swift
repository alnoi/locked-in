import LockedInData
import LockedInDomain
import SwiftUI

struct CustomScriptsSettings: View {
  @Bindable var model: AppModel
  @State private var editor: CustomScriptDefinition?
  @State private var details: CustomScriptRunReport?
  @State private var deleting: CustomScriptDefinition?
  @State private var errorMessage: String?
  private var busy: Bool { !model.runningScriptIDs.isEmpty }

  var body: some View {
    #if os(macOS)
    VStack(alignment: .leading, spacing: 22) {
      SettingsCard(title: "Кастомный скрипт", caption: "Код, токены и журнал хранятся на этом Mac. Созданные задачи синхронизируются обычным способом.") {
        HStack(alignment: .top, spacing: 12) {
          Image(systemName: "curlybraces").font(.system(size: 23, weight: .medium))
            .foregroundStyle(Color.accent).frame(width: 42, height: 42)
            .background(Color.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
          VStack(alignment: .leading, spacing: 5) {
            Text("Твои источники задач").font(.system(size: 14, weight: .semibold))
            Text("Получай рабочие задачи через сеть этого устройства, включая корпоративный VPN.")
              .font(.system(size: 12)).foregroundStyle(.secondary)
          }
        }
        Button("Добавить скрипт", systemImage: "plus") { editor = CustomScriptDefinition() }
          .buttonStyle(.borderedProminent).disabled(busy)
      }
      if let message = model.customScriptsLoadError {
        VStack(alignment: .leading, spacing: 10) {
          EditorFooter(message: message)
          Button("Повторить загрузку") { model.loadCustomScripts() }.buttonStyle(.bordered).disabled(busy)
        }
      }
      ForEach(model.customScripts) { script in scriptRow(script) }
      if !model.customScriptRuns.isEmpty {
        SettingsCard(title: "Последние запуски") {
          VStack(spacing: 0) {
            ForEach(Array(model.customScriptRuns.prefix(3).enumerated()), id: \.element.id) { index, report in
              if index > 0 { Divider().padding(.vertical, 10) }
              reportButton(report, showName: true)
            }
          }
        }
      }
      EditorFooter(message: errorMessage)
    }
    .task { model.loadCustomScripts() }
    .sheet(item: $editor) { CustomScriptEditor(model: model, definition: $0) }
    .sheet(item: $details) { CustomScriptRunDetails(report: $0) }
    .confirmationDialog("Удалить скрипт?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
      Button("Удалить", role: .destructive) {
        guard let script = deleting else { return }
        do { try model.deleteCustomScript(script.id); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
        deleting = nil
      }
      Button("Отмена", role: .cancel) { deleting = nil }
    } message: { Text("Импортированные задачи останутся на месте.") }
    #else
    SettingsCard(title: "Кастомный скрипт") {
      Label("Исполнение доступно на Mac", systemImage: "desktopcomputer")
        .font(.system(size: 14, weight: .semibold))
      Text("Добавь скрипт в TrackIt на Mac и запускай его вручную или кнопкой «Обновить всё». Созданные задачи появятся здесь после синхронизации.")
        .font(.system(size: 13)).foregroundStyle(.secondary)
    }
    #endif
  }

  private func scriptRow(_ script: CustomScriptDefinition) -> some View {
    SettingsCard(title: script.name) {
      HStack(spacing: 8) {
        Label(script.enabled ? "Запускается при обновлении" : "Только ручной запуск",
          systemImage: script.enabled ? "arrow.clockwise" : "hand.tap")
          .font(.caption).foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Menu {
          Button("Изменить", systemImage: "pencil") { editor = script }
          Button("Удалить скрипт", systemImage: "trash", role: .destructive) { deleting = script }
        } label: { Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle()) }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(busy)
          .accessibilityLabel("Действия со скриптом «" + script.name + "»")
      }
      Text(destination(for: script)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
      HStack(spacing: 8) {
        Button(model.runningScriptIDs.contains(script.id) ? "Выполняется…" : "Запустить", systemImage: "play.fill") {
          Task { _ = await model.runCustomScript(script) }
        }.buttonStyle(.borderedProminent).disabled(busy)
        Button("Проверить", systemImage: "checkmark.shield") {
          Task { if let report = await model.runCustomScript(script, preview: true) { details = report } }
        }.buttonStyle(.bordered).disabled(busy)
        Button("Изменить") { editor = script }.buttonStyle(.bordered).disabled(busy)
        if model.runningScriptIDs.contains(script.id) { ProgressView().controlSize(.small) }
      }
      if let latest = model.customScriptRuns.first(where: { $0.scriptID == script.id }) {
        reportButton(latest, showName: false)
      }
    }
  }
  private func reportButton(_ report: CustomScriptRunReport, showName: Bool) -> some View {
    Button { details = report } label: {
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: report.success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
          .foregroundStyle(report.success ? Color.green : .red).padding(.top, 1)
        VStack(alignment: .leading, spacing: 4) {
          if showName { Text(report.scriptName).font(.system(size: 12, weight: .semibold)) }
          Text(report.message).font(.caption).foregroundStyle(.primary).lineLimit(3)
          HStack(spacing: 7) {
            Text(report.httpStatus.map { "HTTP \($0)" } ?? "Без HTTP-ответа")
            Text("·")
            Text(report.startedAt.formatted(date: .abbreviated, time: .shortened))
          }.font(.system(size: 10)).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
      }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityHint("Открыть подробный журнал запуска")
  }
  private func destination(for script: CustomScriptDefinition) -> String {
    let list = script.listID.flatMap { id in model.snapshot.lists.first { $0.id == id }?.name } ?? "Входящие"
    let project = script.projectID.flatMap { id in model.snapshot.projects.first { $0.id == id }?.title }
    return "Список: " + list + (project.map { " · Проект: " + $0 } ?? "")
  }
}
