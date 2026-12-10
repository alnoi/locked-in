#if os(macOS)
import AppKit
import LockedInDomain
import SwiftUI
import UniformTypeIdentifiers

struct CenteredNoteFilePicker: NSViewRepresentable {
  @Binding var isPresented: Bool
  let completion: (Result<URL, Error>) -> Void
  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView { NSView() }
  func updateNSView(_ view: NSView, context: Context) {
    context.coordinator.dismiss = { isPresented = false }
    context.coordinator.completion = completion
    guard isPresented, view.window != nil else { return }
    context.coordinator.show(on: view.window?.screen ?? NSScreen.main)
  }
  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
    coordinator.panel?.cancel(nil)
  }
  @MainActor final class Coordinator {
    var panel: NSOpenPanel?
    var dismiss: (() -> Void)?
    var completion: ((Result<URL, Error>) -> Void)?
    func show(on screen: NSScreen?) {
      guard panel == nil else { return }
      let picker = NSOpenPanel()
      picker.title = "Прикрепить файл"
      picker.prompt = "Прикрепить"
      picker.canChooseFiles = true
      picker.canChooseDirectories = false
      picker.allowsMultipleSelection = false
      picker.allowedContentTypes = [.data]
      panel = picker
      center(picker, on: screen)
      picker.begin { [weak self, weak picker] response in
        guard let self else { return }
        let result: Result<URL, Error>
        if response == .OK, let url = picker?.url { result = .success(url) }
        else { result = .failure(CocoaError(.userCancelled)) }
        self.panel = nil
        self.completion?(result)
        self.dismiss?()
      }
      center(picker, on: screen)
    }
    private func center(_ panel: NSOpenPanel, on screen: NSScreen?) {
      guard let screen else { panel.center(); return }
      let bounds = screen.visibleFrame
      panel.setFrameOrigin(NSPoint(x: bounds.midX - panel.frame.width / 2,
        y: bounds.midY - panel.frame.height / 2))
    }
  }
}
#endif
