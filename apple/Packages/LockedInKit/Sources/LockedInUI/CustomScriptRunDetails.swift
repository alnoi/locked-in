import LockedInData
import SwiftUI

struct CustomScriptRunDetails: View {
  var report: CustomScriptRunReport
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: report.success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
          .foregroundStyle(report.success ? Color.green : .red).font(.title2)
        VStack(alignment: .leading, spacing: 4) {
          Text(report.scriptName).font(.title3.weight(.semibold))
          Text(report.preview ? "Проверка без импорта" : "Ручной импорт").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button { dismiss() } label: {
          Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .frame(width: 28, height: 28).background(Color.primary.opacity(0.06), in: Circle())
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Закрыть журнал")
      }.padding(20)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text(report.httpLabel).font(.system(.callout, design: .monospaced).weight(.semibold))
              Spacer()
              Text(String(format: "%.1f с", report.finishedAt.timeIntervalSince(report.startedAt)))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(report.message).font(.callout).foregroundStyle(report.success ? Color.primary : .red)
            Text(report.startedAt.formatted(date: .abbreviated, time: .standard))
              .font(.caption).foregroundStyle(.secondary)
          }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
          if !report.previewTasks.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
              Text("Полученные задачи · \(report.previewTasks.count)").font(.callout.weight(.semibold))
              ForEach(Array(report.previewTasks.enumerated()), id: \.offset) { index, title in
                HStack(alignment: .top, spacing: 8) {
                  Text("\(index + 1)").foregroundStyle(.tertiary).monospacedDigit().frame(minWidth: 18)
                  Text(title).frame(maxWidth: .infinity, alignment: .leading)
                }.font(.caption)
              }
            }.padding(14).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
          }
          Text("Журнал запуска").font(.callout.weight(.semibold))
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(report.logs) { log in
              HStack(alignment: .top, spacing: 10) {
                Text(log.timestamp.formatted(.dateTime.hour().minute().second()))
                  .foregroundStyle(.tertiary).fixedSize()
                Text(log.message).foregroundStyle(log.level == "error" ? Color.red : Color.primary.opacity(0.8))
                  .frame(maxWidth: .infinity, alignment: .leading)
              }.font(.system(size: 11, design: .monospaced))
            }
          }
        }.padding(20).textSelection(.enabled)
      }
    }.background(.regularMaterial).dismissOnOutsideClick()
      .submitOnEnter { dismiss() }
      #if os(macOS)
      .frame(width: 660, height: 570)
      #endif
  }
}

struct CustomScriptStatusBanner: View {
  @Bindable var model: AppModel
  var open: (CustomScriptRunReport) -> Void
  var body: some View {
    if model.customScriptRunningScope == model.customScriptScopeKey, let name = model.customScriptRunningName {
      HStack(spacing: 12) {
        ProgressView().controlSize(.small)
        VStack(alignment: .leading, spacing: 3) {
          Text(name).font(.callout.weight(.medium)).lineLimit(1)
          Text("Выполняется локальный скрипт…").font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
      }.padding(14).frame(maxWidth: 480).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.primary.opacity(0.08)))
    } else if let report = model.customScriptToast {
      HStack(spacing: 10) {
        Button { open(report) } label: {
          HStack(spacing: 12) {
            Image(systemName: report.success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
              .foregroundStyle(report.success ? Color.green : .red)
            VStack(alignment: .leading, spacing: 3) {
              Text(report.httpLabel).font(.callout.weight(.semibold))
              Text(report.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("Открыть подробный журнал запуска")
        Button { withAnimation(.easeOut(duration: 0.15)) { model.customScriptToast = nil } } label: {
          Image(systemName: "xmark").font(.caption).foregroundStyle(.secondary).frame(width: 24, height: 28)
        }.buttonStyle(.plain).accessibilityLabel("Скрыть результат скрипта")
      }.padding(14).frame(maxWidth: 480).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.primary.opacity(0.08)))
    }
  }
}
