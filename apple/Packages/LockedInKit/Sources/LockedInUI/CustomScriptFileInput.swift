import Foundation
import LockedInDomain
import SwiftUI
import UniformTypeIdentifiers

enum CustomScriptFileKind: Equatable, Sendable {
  case code, configuration
  var maximumBytes: Int { self == .code ? 256 * 1024 : 32 * 1024 }
  var extensions: Set<String> { self == .code ? ["js", "mjs", "txt"] : ["json", "txt"] }
  var hint: String { self == .code ? "JS / MJS / TXT · UTF-8 · до 256 КиБ" : "JSON / TXT · UTF-8 · до 32 КиБ" }
  var types: [UTType] { self == .code ? [.javaScript, .plainText] : [.json, .plainText] }
  var title: String { self == .code ? "Выбрать JavaScript-файл" : "Выбрать JSON-настройки" }
}

struct CustomScriptFileInput: View {
  @Binding var text: String
  var kind: CustomScriptFileKind
  var height: CGFloat
  var disabled = false
  var onInteractionChange: (Bool) -> Void = { _ in }
  @State private var pickerOpen = false
  @State private var reading = false
  @State private var targeted = false
  @State private var filename: String?
  @State private var fileError: String?
  @State private var interaction = NoteAttachmentInteraction()
  private var unavailable: Bool { disabled || reading || pickerOpen }
  private var border: Color { fileError != nil ? .red : targeted ? .accent : Color.primary.opacity(0.07) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Button("Выбрать файл", systemImage: "doc.badge.plus") {
          fileError = nil
          beginInteraction()
          pickerOpen = true
        }.buttonStyle(.borderless).font(.caption).disabled(unavailable)
        if reading { ProgressView().controlSize(.small) }
        if let filename {
          Text(filename).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
        Spacer(minLength: 0)
      }
      editor.frame(height: height)
        .overlay(alignment: .topLeading) {
          if kind == .code && text.isEmpty {
            Text("Вставь сюда скрипт или перетащи файл")
              .font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
              .padding(8).allowsHitTesting(false)
          }
        }
        .background(targeted ? Color.accent.opacity(0.07) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(border, lineWidth: targeted || fileError != nil ? 1.5 : 1))
      Text(fileError ?? kind.hint).font(.caption2)
        .foregroundStyle(fileError == nil ? Color.secondary : .red)
        .fixedSize(horizontal: false, vertical: true)
    }
    #if os(macOS)
    .background {
      ScriptSourceFilePicker(isPresented: $pickerOpen, kind: kind) { result in
        switch result {
        case .success(let url): load([url])
        case .failure(let error):
          if (error as? CocoaError)?.code != .userCancelled { fileError = "Не удалось выбрать файл. Попробуй снова." }
          endInteraction()
        }
      }.allowsHitTesting(false)
    }
    #else
    .fileImporter(isPresented: $pickerOpen, allowedContentTypes: kind.types, allowsMultipleSelection: false) { result in
      switch result {
      case .success(let urls): load(urls)
      case .failure(let error):
        if (error as? CocoaError)?.code != .userCancelled { fileError = "Не удалось выбрать файл. Попробуй снова." }
        endInteraction()
      }
    }
    .onChange(of: pickerOpen) { _, shown in if !shown && !reading { endInteraction() } }
    #endif
    .onDisappear { interaction.end(); onInteractionChange(false) }
  }

  @ViewBuilder private var editor: some View {
    #if os(macOS)
    ScriptSourceTextView(text: $text, disabled: unavailable, targeted: $targeted, dropped: load)
    #else
    TextEditor(text: $text).font(.system(size: 12, design: .monospaced))
      .scrollContentBackground(.hidden).padding(8).autocorrectionDisabled().disabled(unavailable)
      .onDrop(of: [UTType.fileURL.identifier], isTargeted: $targeted) { providers in
        guard !unavailable, providers.count == 1, let provider = providers.first else {
          fileError = "Перетащи один файл."; return false
        }
        beginInteraction()
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { value, _ in
          let url = (value as? URL) ?? (value as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
          Task { @MainActor in
            if let url { load([url]) }
            else { fileError = "Не удалось прочитать перетащенный файл."; endInteraction() }
          }
        }
        return true
      }
    #endif
  }
  private func beginInteraction() { interaction.begin(); onInteractionChange(true) }
  private func endInteraction() {
    // Let the picker/drop's closing event finish before the parent watches outside clicks again.
    DispatchQueue.main.async { interaction.end(); onInteractionChange(false) }
  }
  private func load(_ urls: [URL]) {
    targeted = false
    guard !disabled, !reading else { endInteraction(); return }
    guard urls.count == 1, let url = urls.first else {
      fileError = "Перетащи один файл."; endInteraction(); return
    }
    beginInteraction()
    reading = true
    fileError = nil
    let selectedKind = kind
    Task { @MainActor in
      defer { reading = false; endInteraction() }
      do {
        let contents = try await Task.detached(priority: .userInitiated) {
          try ScriptSourceFileReader.read(url, kind: selectedKind)
        }.value
        text = contents
        filename = url.lastPathComponent
      } catch { fileError = (error as? ScriptSourceFileError)?.localizedDescription ?? "Не удалось прочитать файл. Проверь доступ к нему." }
    }
  }
}

private enum ScriptSourceFileError: LocalizedError {
  case format(String), tooLarge(Int), text, empty, configuration
  var errorDescription: String? {
    switch self {
    case .format(let value): "Выбери файл " + value + "."
    case .tooLarge(let bytes): "Файл должен занимать не больше \(bytes / 1024) КиБ."
    case .text: "Нужен обычный текстовый файл в кодировке UTF-8."
    case .empty: "В выбранном файле нет текста."
    case .configuration: "В файле настроек должен быть корректный JSON-объект."
    }
  }
}
private enum ScriptSourceFileReader {
  static func read(_ url: URL, kind: CustomScriptFileKind) throws -> String {
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
    guard url.isFileURL, kind.extensions.contains(url.pathExtension.lowercased()) else {
      throw ScriptSourceFileError.format(kind == .code ? ".js, .mjs или .txt" : ".json или .txt")
    }
    let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard properties.isRegularFile == true else { throw ScriptSourceFileError.text }
    guard (properties.fileSize ?? 0) <= kind.maximumBytes else { throw ScriptSourceFileError.tooLarge(kind.maximumBytes) }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var data = Data()
    while data.count <= kind.maximumBytes {
      let chunk = try file.read(upToCount: min(64 * 1024, kind.maximumBytes + 1 - data.count)) ?? Data()
      if chunk.isEmpty { break }
      data.append(chunk)
    }
    guard data.count <= kind.maximumBytes else { throw ScriptSourceFileError.tooLarge(kind.maximumBytes) }
    if data.starts(with: [0xef, 0xbb, 0xbf]) { data.removeFirst(3) }
    guard !data.contains(0), let text = String(data: data, encoding: .utf8) else { throw ScriptSourceFileError.text }
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ScriptSourceFileError.empty }
    if kind == .configuration {
      guard let value = try? ScriptJSONValue.parse(json: text), value.objectValue != nil else { throw ScriptSourceFileError.configuration }
    }
    return text
  }
}

#if os(macOS)
import AppKit

private struct ScriptSourceFilePicker: NSViewRepresentable {
  @Binding var isPresented: Bool
  var kind: CustomScriptFileKind
  var completion: (Result<URL, Error>) -> Void
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView { NSView() }
  func updateNSView(_ view: NSView, context: Context) {
    context.coordinator.completion = completion
    context.coordinator.dismiss = { isPresented = false }
    guard isPresented, view.window != nil else { return }
    context.coordinator.show(kind: kind, screen: view.window?.screen ?? NSScreen.main)
  }
  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.panel?.cancel(nil) }
  @MainActor final class Coordinator {
    var panel: NSOpenPanel?
    var completion: ((Result<URL, Error>) -> Void)?
    var dismiss: (() -> Void)?
    func show(kind: CustomScriptFileKind, screen: NSScreen?) {
      guard panel == nil else { return }
      let picker = NSOpenPanel()
      picker.title = kind.title; picker.prompt = "Выбрать"
      picker.canChooseFiles = true; picker.canChooseDirectories = false; picker.allowsMultipleSelection = false
      picker.allowedContentTypes = kind.types
      panel = picker
      func center() {
        if let bounds = screen?.visibleFrame {
          picker.setFrameOrigin(NSPoint(x: bounds.midX - picker.frame.width / 2, y: bounds.midY - picker.frame.height / 2))
        } else { picker.center() }
      }
      center()
      picker.begin { [weak self, weak picker] result in
        guard let self else { return }
        self.panel = nil
        self.dismiss?()
        if result == .OK, let url = picker?.url { self.completion?(.success(url)) }
        else { self.completion?(.failure(CocoaError(.userCancelled))) }
      }
      center()
    }
  }
}

private struct ScriptSourceTextView: NSViewRepresentable {
  @Binding var text: String
  var disabled: Bool
  @Binding var targeted: Bool
  var dropped: ([URL]) -> Void
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = SourceScrollView()
    scroll.drawsBackground = false; scroll.contentView.drawsBackground = false
    scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
    let view = SourceTextView(frame: scroll.contentView.bounds)
    view.drawsBackground = false; view.backgroundColor = .clear
    view.isRichText = false; view.importsGraphics = false; view.allowsUndo = true
    view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticSpellingCorrectionEnabled = false; view.isContinuousSpellCheckingEnabled = false
    view.isAutomaticTextReplacementEnabled = false; view.isAutomaticLinkDetectionEnabled = false
    view.isVerticallyResizable = true; view.isHorizontallyResizable = false
    view.minSize = .zero
    view.maxSize = NSSize(width: .greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    view.autoresizingMask = [.width]
    view.textContainerInset = NSSize(width: 8, height: 8)
    view.textContainer?.widthTracksTextView = true
    view.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
    view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    view.textColor = .labelColor; view.insertionPointColor = NSColor(Color.accent)
    view.delegate = context.coordinator
    view.registerForDraggedTypes([.fileURL, .string])
    scroll.documentView = view
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.parent = self
    guard let view = scroll.documentView as? SourceTextView else { return }
    view.isEditable = !disabled && context.environment.isEnabled
    view.acceptsFiles = view.isEditable
    view.targetChanged = { value in if targeted != value { targeted = value } }
    view.dropped = dropped
    let appearance: NSAppearance.Name = context.environment.colorScheme == .dark ? .darkAqua : .aqua
    if scroll.appearance?.name != appearance { scroll.appearance = NSAppearance(named: appearance) }
    if view.string != text && !view.hasMarkedText() {
      let selection = view.selectedRange()
      view.string = text
      view.setSelectedRange(NSRange(location: min(selection.location, text.utf16.count), length: 0))
    }
  }
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: ScriptSourceTextView
    init(_ parent: ScriptSourceTextView) { self.parent = parent }
    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      parent.text = view.string
    }
  }
  final class SourceScrollView: NSScrollView {
    override func layout() {
      super.layout()
      guard let view = documentView as? NSTextView else { return }
      let size = contentSize
      view.minSize = NSSize(width: 0, height: size.height)
      if view.frame.width != size.width || view.frame.height < size.height {
        view.setFrameSize(NSSize(width: size.width, height: max(size.height, view.frame.height)))
      }
    }
  }
  final class SourceTextView: NSTextView {
    var acceptsFiles = true
    var targetChanged: ((Bool) -> Void)?
    var dropped: (([URL]) -> Void)?
    private func hasFiles(_ sender: any NSDraggingInfo) -> Bool {
      sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
      if hasFiles(sender) { targetChanged?(acceptsFiles); return acceptsFiles ? .copy : [] }
      return super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
      if hasFiles(sender) { targetChanged?(acceptsFiles); return acceptsFiles ? .copy : [] }
      return super.draggingUpdated(sender)
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
      targetChanged?(false); super.draggingExited(sender)
    }
    override func draggingEnded(_ sender: any NSDraggingInfo) {
      targetChanged?(false); super.draggingEnded(sender)
    }
    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
      hasFiles(sender) ? acceptsFiles : super.prepareForDragOperation(sender)
    }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
      guard hasFiles(sender) else { return super.performDragOperation(sender) }
      targetChanged?(false)
      guard acceptsFiles else { return false }
      let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ?? [])
        .compactMap { ($0 as? NSURL).map { $0 as URL } }
      dropped?(urls)
      return true
    }
  }
}
#endif
