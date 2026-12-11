import LockedInData
import LockedInDomain
import SwiftUI

struct CustomScriptEditor: View {
  @Bindable var model: AppModel
  @Environment(\.dismiss) private var dismiss
  @State private var draft: CustomScriptDefinition
  @State private var secretRows: [ScriptSecretRow] = []
  @State private var secretsLoaded = false
  @State private var errorMessage: String?
  @State private var details: CustomScriptRunReport?
  @State private var showManual = false
  @State private var fileInteraction = false
  @State private var saving = false
  private var busy: Bool { saving || !model.runningScriptIDs.isEmpty }

  init(model: AppModel, definition: CustomScriptDefinition) {
    self.model = model
    _draft = State(initialValue: definition)
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text("Кастомный скрипт").font(.system(size: 17, weight: .semibold))
          Text("Только на этом Mac").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button { showManual = true } label: {
          Label("Мануал", systemImage: "book.closed").font(.caption)
        }.buttonStyle(.borderless).disabled(busy || fileInteraction)
        Button { dismiss() } label: {
          Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary).frame(width: 28, height: 28)
            .background(Color.primary.opacity(0.06), in: Circle())
        }.buttonStyle(.plain).accessibilityLabel("Закрыть редактор скрипта")
          .keyboardShortcut(.cancelAction).disabled(busy || fileInteraction)
      }.padding(.horizontal, 22).padding(.vertical, 15)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          TextField("Название скрипта", text: $draft.name).textFieldStyle(.plain)
            .font(.system(size: 23, weight: .semibold, design: .rounded))
            .padding(14).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
          Toggle("Запускать при «Обновить всё»", isOn: $draft.enabled).toggleStyle(.switch).controlSize(.small)
            .font(.system(size: 13))
          SettingsCard(title: "JavaScript", caption: "Функция async function run(ctx) возвращает { version: 1, tasks: [...] }. Shift+Enter — новая строка; Enter — сохранить.") {
            HStack {
              Label("run(ctx)", systemImage: "curlybraces").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
              Spacer()
            }
            CustomScriptFileInput(text: $draft.code, kind: .code, height: 225, disabled: busy,
              onInteractionChange: { fileInteraction = $0 })
          }
          SettingsCard(title: "Настройки · ctx.config", caption: "JSON-объект, например {\"url\": \"https://example.com/api/tasks\"}. Токены добавляй в раздел ниже.") {
            CustomScriptFileInput(text: $draft.configJSON, kind: .configuration, height: 84, disabled: busy,
              onInteractionChange: { fileInteraction = $0 })
          }
          SettingsCard(title: "Секреты · ctx.secrets", caption: "Значения сохраняются в Keychain отдельно от кода и настроек.") {
            if !secretsLoaded {
              HStack {
                Text("Секреты ещё не загружены.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Повторить", action: loadSecrets).buttonStyle(.bordered)
              }
            }
            ForEach($secretRows) { $row in
              HStack(spacing: 8) {
                TextField("Ключ, например token", text: $row.key).textFieldStyle(.plain)
                  .font(.system(size: 12, design: .monospaced)).frame(width: 175)
                  .padding(10).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                SecureField("Значение", text: $row.value).textFieldStyle(.plain)
                  .padding(10).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                Button { secretRows.removeAll { $0.id == row.id } } label: {
                  Image(systemName: "minus.circle").foregroundStyle(.secondary).frame(width: 24, height: 24)
                }.buttonStyle(.plain).accessibilityLabel("Удалить секрет")
              }
            }
            Button("Добавить секрет", systemImage: "plus") { secretRows.append(ScriptSecretRow()) }
              .buttonStyle(.borderless).font(.caption).disabled(!secretsLoaded)
          }
          destination
          EditorFooter(message: errorMessage)
        }.padding(22)
      }.disabled(busy || fileInteraction)
      Divider()
      HStack(spacing: 10) {
        Button("Закрыть") { dismiss() }.buttonStyle(.bordered).disabled(busy || fileInteraction)
        Spacer()
        if busy { ProgressView().controlSize(.small) }
        Button("Проверить", systemImage: "checkmark.shield", action: preview)
          .buttonStyle(.bordered).disabled(busy || fileInteraction || !secretsLoaded)
        Button("Сохранить", action: save).buttonStyle(.borderedProminent)
          .disabled(busy || fileInteraction || !secretsLoaded || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.padding(.horizontal, 22).padding(.vertical, 14)
    }
    .background(.regularMaterial)
    .interactiveDismissDisabled(busy || fileInteraction)
    .dismissOnOutsideClick(enabled: !busy && !fileInteraction && details == nil && !showManual)
    .submitOnEnter(enabled: !busy && !fileInteraction && details == nil && !showManual && secretsLoaded, perform: save)
    .sheet(item: $details) { CustomScriptRunDetails(report: $0) }
    .sheet(isPresented: $showManual) { CustomScriptManual() }
    .task { loadSecrets() }
    #if os(macOS)
    .frame(width: 700, height: 680)
    #endif
  }
  private var projectMenuTitles: [String] {
    var titles = ["Без проекта"] + model.snapshot.projects.filter { !$0.completed }.map(\.title)
    if let id = draft.projectID, !model.snapshot.projects.contains(where: { $0.id == id && !$0.completed }) {
      titles.append("Проект недоступен")
    }
    return titles
  }
  private var destination: some View {
    SettingsCard(title: "Куда добавлять задачи") {
      Picker("Список", selection: $draft.listID) {
        Text("Входящие").tag(UUID?.none)
        ForEach(model.snapshot.rootLists) { Text($0.name).tag(Optional($0.id)) }
        if let id = draft.listID, !model.snapshot.rootLists.contains(where: { $0.id == id }) {
          Text("Список недоступен").tag(Optional(id))
        }
      }
      Picker("Проект", selection: $draft.projectID) {
        Text("Без проекта").tag(UUID?.none)
        ForEach(model.snapshot.projects.filter { !$0.completed }) { Text($0.title).tag(Optional($0.id)) }
        if let id = draft.projectID, !model.snapshot.projects.contains(where: { $0.id == id && !$0.completed }) {
          Text("Проект недоступен").tag(Optional(id))
        }
      }.boundedTaskSelectionMenu(.projects, titles: projectMenuTitles)
      if !model.snapshot.tags.isEmpty {
        Divider()
        Text("Общие теги").font(.caption).foregroundStyle(.secondary)
        TagSelection(tags: model.snapshot.tags, selected: $draft.tagIDs)
      }
    }.font(.system(size: 13))
  }
  private func loadSecrets() {
    do {
      let saved = try CustomScriptStore.loadSecrets(id: draft.id, scope: model.customScriptScopeKey)
      secretRows = saved.keys.sorted().map { ScriptSecretRow(key: $0, value: saved[$0] ?? "") }
      secretsLoaded = true
      errorMessage = nil
    } catch { secretsLoaded = false; errorMessage = error.localizedDescription }
  }
  private func checkedSecrets() throws -> [String: String] {
    guard secretsLoaded else { throw TrackerError.validation("Сначала загрузи секреты скрипта.") }
    guard draft.configJSON.utf8.count <= 32 * 1024,
      let config = try? ScriptJSONValue.parse(json: draft.configJSON), config.objectValue != nil else {
      throw TrackerError.validation("Настройки должны быть JSON-объектом размером до 32 КиБ.")
    }
    guard !draft.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw TrackerError.validation("Добавь JavaScript-код с функцией run(ctx).")
    }
    var result: [String: String] = [:]
    for row in secretRows {
      let key = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
      if key.isEmpty && row.value.isEmpty { continue }
      guard !key.isEmpty, key.unicodeScalars.count <= 128 else {
        throw TrackerError.validation("У каждого секрета должно быть название до 128 символов.")
      }
      guard result[key] == nil else { throw TrackerError.validation("Названия секретов не должны повторяться.") }
      result[key] = row.value
    }
    return result
  }
  private func save() {
    guard !busy, !fileInteraction else { return }
    do {
      let secrets = try checkedSecrets()
      saving = true
      defer { saving = false }
      try model.saveCustomScript(draft, secrets: secrets)
      dismiss()
    } catch { errorMessage = error.localizedDescription }
  }
  private func preview() {
    guard !busy, !fileInteraction else { return }
    do {
      let secrets = try checkedSecrets()
      errorMessage = nil
      Task {
        if let report = await model.runCustomScript(draft, preview: true, secretsOverride: secrets) { details = report }
      }
    } catch { errorMessage = error.localizedDescription }
  }
}

private struct ScriptSecretRow: Identifiable {
  let id = UUID()
  var key = ""
  var value = ""
}
