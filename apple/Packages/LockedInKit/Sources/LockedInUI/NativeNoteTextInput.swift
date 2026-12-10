#if os(macOS)
import AppKit
import SwiftUI
import LockedInDomain
import LockedInData

struct NativeNoteTextInput: NSViewRepresentable {
  @Binding var text: String
  let submit: () -> Void
  let attach: (NoteImage) -> Void
  let reportError: (String) -> Void
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.contentView.drawsBackground = false
    scroll.backgroundColor = .clear
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    let field = NoteTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
    field.drawsBackground = false
    field.backgroundColor = .clear
    field.isRichText = false
    field.importsGraphics = false
    field.isVerticallyResizable = true
    field.isHorizontallyResizable = false
    field.autoresizingMask = .width
    field.minSize = .zero
    field.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    field.textContainer?.widthTracksTextView = true
    field.textContainerInset = NSSize(width: 0, height: 4)
    field.textContainer?.lineFragmentPadding = 0
    field.font = .preferredFont(forTextStyle: .body)
    field.textColor = .labelColor
    field.insertionPointColor = NSColor(Color.accent)
    field.allowsUndo = true
    field.delegate = context.coordinator
    field.setAccessibilityLabel("Текст заметки")
    scroll.documentView = field
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let field = scroll.documentView as? NoteTextView else { return }
    context.coordinator.parent = self
    field.submit = submit
    field.attach = attach
    field.reportError = reportError
    if field.isEditable != context.environment.isEnabled { field.isEditable = context.environment.isEnabled }
    let appearance: NSAppearance.Name = context.environment.colorScheme == .dark ? .darkAqua : .aqua
    if field.appearance?.name != appearance { field.appearance = NSAppearance(named: appearance) }
    if field.string != text && !field.hasMarkedText() {
      field.string = text
      field.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
    }
  }
  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
    guard let width = proposal.width, width > 0, let field = nsView.documentView as? NoteTextView,
      let container = field.textContainer, let layout = field.layoutManager else { return nil }
    container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
    layout.ensureLayout(for: container)
    let fullHeight = max(26, ceil(layout.usedRect(for: container).height + 8))
    field.setFrameSize(NSSize(width: width, height: fullHeight))
    return CGSize(width: width, height: min(148, fullHeight))
  }
  final class Coordinator: NSObject, NSTextViewDelegate {
    var parent: NativeNoteTextInput
    init(_ parent: NativeNoteTextInput) { self.parent = parent }
    func textDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSTextView else { return }
      parent.text = field.string
    }
  }
  final class NoteTextView: NSTextView {
    var submit: (() -> Void)?
    var attach: ((NoteImage) -> Void)?
    var reportError: ((String) -> Void)?
    override func keyDown(with event: NSEvent) {
      let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
      if [36, 76].contains(event.keyCode), !hasMarkedText() {
        if modifiers == .shift { insertText("\n", replacementRange: selectedRange()); return }
        if modifiers.isEmpty { submit?(); return }
      }
      if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "v" {
        paste(nil)
        return
      }
      super.keyDown(with: event)
    }
    override func paste(_ sender: Any?) {
      guard NoteFileImport.hasPasteboardAttachment else { super.paste(sender); return }
      do { for value in try NoteFileImport.pasteboard() { attach?(value) } }
      catch { reportError?(UserFacingErrors.message(error)) }
    }
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
      if item.action == #selector(paste(_:)), NoteFileImport.hasPasteboardAttachment { return true }
      return super.validateUserInterfaceItem(item)
    }
  }
}
#endif
