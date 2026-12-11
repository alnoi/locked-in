import LockedInData
import LockedInDomain
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct IntegrationTokenSettings: View {
  @Bindable var model: AppModel
  @State private var status: IntegrationTokenStatus?
  @State private var issued: IssuedIntegrationToken?
  @Binding var working: Bool
  @State private var loading = false
  @State private var error: String?
  @State private var confirmReplace = false
  @State private var confirmRevoke = false
  var body: some View {
    SettingsCard(title: "MCP · доступ для ассистента", caption: "Один токен на аккаунт. Новый токен сразу отключает предыдущий.") {
      VStack(alignment: .leading, spacing: 12) {
        Label("Задачи, календарь и планирование из чата", systemImage: "point.3.connected.trianglepath.dotted")
          .font(.system(size: 13, weight: .medium))
        if model.settings.mode != .server {
          Text("Для MCP нужно подключение к серверу.").font(.caption).foregroundStyle(.secondary)
        } else if let error {
          Text(error).font(.caption).foregroundStyle(.red)
          Button("Повторить") { Task { await load() } }.disabled(working || loading)
        } else if let status {
          Text(status.exists ? "Токен создан" : "Токен ещё не создан").font(.caption).foregroundStyle(.secondary)
          if let date = status.createdAt { Text(date, format: .dateTime.day().month().year().hour().minute()).font(.caption2).foregroundStyle(.secondary) }
          HStack {
            Button(status.exists ? "Создать новый токен" : "Создать токен") {
              if status.exists { confirmReplace = true } else { Task { await rotate() } }
            }.buttonStyle(.borderedProminent).disabled(working)
            if status.exists {
              Button("Отозвать", role: .destructive) { confirmRevoke = true }.disabled(working)
            }
            if working { ProgressView().controlSize(.small) }
          }
        } else { ProgressView().controlSize(.small) }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: model.settings.identity) { status = nil; issued = nil; error = nil; await load() }
    .sheet(item: $issued) { IntegrationTokenDisclosure(value: $0) }
    .confirmationDialog("Создать новый токен?", isPresented: $confirmReplace, titleVisibility: .visible) {
      Button("Создать и заменить предыдущий") { Task { await rotate() } }
    } message: { Text("Старый токен сразу перестанет работать. Его потребуется заменить в настройках MCP.") }
    .confirmationDialog("Отозвать токен MCP?", isPresented: $confirmRevoke, titleVisibility: .visible) {
      Button("Отозвать токен", role: .destructive) { Task { await revoke() } }
    }
  }
  private func client() throws -> HTTPRepository {
    guard model.settings.mode == .server, let session = model.authSession else {
      throw AuthenticationError.sessionExpired
    }
    return HTTPRepository(baseURL: try model.settings.validatedURL(), accessToken: session.accessToken)
  }
  private func load() async {
    guard model.settings.mode == .server else { return }
    let source = model.settings.identity
    loading = true
    defer { loading = false }
    do {
      let value = try await client().integrationTokenStatus()
      guard source == model.settings.identity else { return }
      status = value; error = nil
    } catch { if source == model.settings.identity { self.error = UserFacingErrors.message(error) } }
  }
  private func rotate() async {
    guard !working else { return }
    let source = model.settings.identity
    working = true
    defer { working = false }
    do {
      let value = try await client().rotateIntegrationToken()
      guard source == model.settings.identity else { return }
      issued = value; error = nil
      status = IntegrationTokenStatus(exists: true, createdAt: value.createdAt)
    } catch { if source == model.settings.identity { self.error = UserFacingErrors.message(error) } }
  }
  private func revoke() async {
    guard !working else { return }
    working = true
    defer { working = false }
    let source = model.settings.identity
    do {
      let api = try client()
      try await api.revokeIntegrationToken()
      guard source == model.settings.identity else { return }
      status = IntegrationTokenStatus(exists: false); error = nil
    } catch { if source == model.settings.identity { self.error = UserFacingErrors.message(error) } }
  }
}
private struct IntegrationTokenDisclosure: View {
  let value: IssuedIntegrationToken
  @Environment(\.dismiss) private var dismiss
  @State private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Label("Токен MCP", systemImage: "key.fill").font(.title2.bold())
      Text("Скопируй токен сейчас — больше мы его не покажем.").font(.headline)
      Text("Он даёт доступ к твоим задачам. Храни его локально и не отправляй в чат или Git.")
        .font(.subheadline).foregroundStyle(.secondary)
      Text(value.token).font(.system(.body, design: .monospaced)).textSelection(.enabled)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
      HStack {
        Button(copied ? "Скопировано" : "Скопировать", systemImage: copied ? "checkmark" : "doc.on.doc") {
          #if os(macOS)
          NSPasteboard.general.clearContents(); NSPasteboard.general.setString(value.token, forType: .string)
          #else
          UIPasteboard.general.string = value.token
          #endif
          copied = true
        }.buttonStyle(.borderedProminent)
        Spacer()
        Button("Готово") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(24)
    .dismissOnOutsideClick()
    .submitOnEnter { dismiss() }
    #if os(macOS)
    .frame(width: 460)
    #endif
  }
}
