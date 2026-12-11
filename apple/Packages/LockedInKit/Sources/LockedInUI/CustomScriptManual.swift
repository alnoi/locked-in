import SwiftUI
import UniformTypeIdentifiers

struct CustomScriptManual: View {
  @Environment(\.dismiss) private var dismiss
  @State private var section = CustomScriptManualContent.Section.start
  @State private var exporting = false
  @State private var exportError: String?
  @State private var interaction = NoteAttachmentInteraction()

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "book.closed").font(.title2).foregroundStyle(Color.accent)
        VStack(alignment: .leading, spacing: 3) {
          Text("Кастомные скрипты").font(.system(size: 18, weight: .semibold))
          Text("Мануал · контракт версии 1").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button { dismiss() } label: {
          Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary).frame(width: 28, height: 28)
            .background(Color.primary.opacity(0.06), in: Circle())
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Закрыть мануал")
          .disabled(exporting)
      }.padding(20)
      Divider()
      Picker("Раздел мануала", selection: $section) {
        ForEach(CustomScriptManualContent.Section.allCases) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.vertical, 14)
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          ForEach(Array(CustomScriptManualContent.cards(for: section).enumerated()), id: \.offset) { _, card in
            SettingsCard(title: card.title) {
              ForEach(Array(card.items.enumerated()), id: \.offset) { _, item in
                itemView(item)
              }
            }
          }
        }.font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 20).padding(.bottom, 24).textSelection(.enabled)
      }.id(section)
      Divider()
      HStack(spacing: 12) {
        Text(exportError ?? "Markdown · все разделы и примеры")
          .font(.caption).foregroundStyle(exportError == nil ? Color.secondary : .red)
        Spacer(minLength: 0)
        Button("Скачать мануал", systemImage: "square.and.arrow.down") {
          exportError = nil
          interaction.begin()
          exporting = true
        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(exporting)
      }.padding(.horizontal, 20).padding(.vertical, 14)
    }
    .background(.regularMaterial)
    .interactiveDismissDisabled(exporting)
    .dismissOnOutsideClick(enabled: !exporting)
    .submitOnEnter(enabled: !exporting) { dismiss() }
    .fileExporter(isPresented: $exporting, document: CustomScriptManualDocument(),
      contentType: CustomScriptManualDocument.contentType, defaultFilename: "TrackIt-Script-Manual.md") { result in
        if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
          exportError = "Не удалось сохранить мануал. Попробуй выбрать другую папку."
        }
      }
    .onChange(of: exporting) { _, value in
      if !value { DispatchQueue.main.async { interaction.end() } }
    }
    .onDisappear { interaction.end() }
    #if os(macOS)
    .frame(width: 760, height: 680)
    #endif
  }

  @ViewBuilder private func itemView(_ item: CustomScriptManualContent.Item) -> some View {
    switch item {
    case .text(let value): Text(value)
    case .secondary(let value): Text(value).foregroundStyle(.secondary)
    case .caption(let value): Text(value).font(.caption).foregroundStyle(.secondary)
    case .step(let number, let title, let detail): step(number, title, detail)
    case .entry(let title, let detail): entry(title, detail)
    case .code(let source): code(source)
    }
  }
  private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Text("\(number)").font(.caption.weight(.semibold)).foregroundStyle(Color.accent)
        .frame(width: 25, height: 25).background(Color.accent.opacity(0.1), in: Circle())
      VStack(alignment: .leading, spacing: 4) {
        Text(title).fontWeight(.semibold)
        Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
  private func entry(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 12, weight: .semibold, design: .monospaced))
      Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private func code(_ source: String) -> some View {
    ScrollView(.horizontal) {
      Text(source).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
        .fixedSize(horizontal: true, vertical: false).padding(12)
    }.background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
  }
}

private struct CustomScriptManualDocument: FileDocument {
  static var contentType: UTType { UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText }
  static var readableContentTypes: [UTType] { [contentType] }
  let content: String
  init() { content = CustomScriptManualContent.markdown }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents, let text = String(data: data, encoding: .utf8) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    content = text
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: Data(content.utf8))
  }
}
