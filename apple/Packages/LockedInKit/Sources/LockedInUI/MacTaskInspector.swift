#if os(macOS)
  import AppKit
  import QuartzCore
  import LockedInDomain
  import SwiftUI

  struct MacTaskInspector: NSViewRepresentable {
    @Bindable var model: AppModel
    var task: TaskRecord
    var centered = false
    @Binding var isPresented: Bool
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
      let binding = $isPresented
      context.coordinator.closed = { binding.wrappedValue = false }
      if !isPresented {
        context.coordinator.close()
        return
      }
      guard !context.coordinator.isShown, view.window != nil else { return }
      let content = TaskEditor(
        model: model, presentation: TaskPresentation(taskID: task.id, input: TaskInput(task)),
        close: { binding.wrappedValue = false }
      )
      .environment(\.locale, locale).environment(\.colorScheme, colorScheme).trackItAccent()
      context.coordinator.show(content, anchoredTo: view, centered: centered, colorScheme: colorScheme)
    }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.close() }
    @MainActor final class Coordinator: NSObject {
      private var panel: InspectorPanel?
      var isShown: Bool { panel?.isVisible == true }
      var closed: (() -> Void)?
      private var clickMonitor: Any?
      private var outsideMonitor: Any?
      func show<Content: View>(_ content: Content, anchoredTo anchor: NSView, centered: Bool, colorScheme: ColorScheme) {
        guard let parent = anchor.window, let screen = parent.screen else { return }
        let task = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screenBounds = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        let visible = parent.frame.intersection(screenBounds)
        let width: CGFloat = centered ? 380 : 392
        let height: CGFloat = 620
        let area = visible.isEmpty ? screenBounds : visible
        var workspace = area
        if let sidebar = BoardSidebarView.views.allObjects.first(where: {
          $0.window === parent && $0.enabled && !$0.isHiddenOrHasHiddenAncestor
        }) {
          let sidebarFrame = parent.convertToScreen(sidebar.convert(sidebar.bounds, to: nil))
          if sidebarFrame.maxX > area.minX && sidebarFrame.minX < area.maxX {
            let left = min(area.maxX, sidebarFrame.maxX)
            workspace = NSRect(x: left, y: area.minY, width: area.maxX - left, height: area.height)
          }
        }
        let prefersRight = task.midX < workspace.midX
        let rightFits = screenBounds.maxX - task.maxX >= width
        let leftFits = task.minX - screenBounds.minX >= width
        let onRight = prefersRight ? (rightFits || !leftFits) : (!leftFits && rightFits)
        let x = centered ? area.midX - width / 2 : onRight ? task.maxX : task.minX - width
        var y = centered ? area.midY - height / 2 : task.midY - height / 2
        if y < area.minY || y + height > area.maxY { y = area.midY - height / 2 }
        y = max(screenBounds.minY, min(y, screenBounds.maxY - height))
        let arrowY = max(24, min(height - 24, height - (task.midY - y)))
        let body = HStack(spacing: 0) {
          if !centered && onRight { InspectorPointer(pointsRight: false)
            .frame(width: 12, height: 22).offset(y: arrowY - height / 2) }
          content
          if !centered && !onRight { InspectorPointer(pointsRight: true)
            .frame(width: 12, height: 22).offset(y: arrowY - height / 2) }
        }.frame(width: width, height: height)
          .environment(\.colorScheme, colorScheme)
        let window = InspectorPanel(contentRect: NSRect(x: x, y: y, width: width, height: height),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.appearance = colorScheme == .light ? NSAppearance(named: .aqua) : parent.effectiveAppearance
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        // Liquid Glass draws the card outline; the panel must not add a rectangular shadow.
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        let hostingView = InspectorHostingView(rootView: body)
        hostingView.centered = centered
        hostingView.arrowOnLeft = onRight
        hostingView.arrowY = arrowY
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentView = hostingView
        panel = window
        let finalFrame = window.frame
        window.setFrame(finalFrame.insetBy(dx: finalFrame.width * 0.06, dy: finalFrame.height * 0.06), display: false)
        window.alphaValue = 0
        parent.addChildWindow(window, ordered: .above)
        window.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
          context.duration = 0.12
          context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
          window.animator().alphaValue = 1
          window.animator().setFrame(finalFrame, display: true)
        }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown])
        { [weak self, weak anchor, weak parent] event in
          guard let self, !NoteAttachmentInteraction.isActive else { return event }
          if event.window === parent {
            let repeatedClick = anchor.map {
              $0.bounds.contains($0.convert(event.locationInWindow, from: nil))
            } ?? false
            self.dismiss()
            if repeatedClick { return nil }
          }
          return event
        }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown])
          { [weak self, weak parent] event in
            MainActor.assumeIsolated {
              guard !NoteAttachmentInteraction.isActive, let parent,
                MacOutsideClickPolicy.shouldDismiss(event, window: parent) else { return }
              self?.dismiss()
            }
          }
      }
      private func dismiss() { close(); closed?() }
      func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor); self.clickMonitor = nil }
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor); self.outsideMonitor = nil }
        if let panel {
          self.panel = nil
          panel.ignoresMouseEvents = true
          let frame = panel.frame
          let target = frame.insetBy(dx: frame.width * 0.06, dy: frame.height * 0.06)
          NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = 0
            panel.animator().setFrame(target, display: true)
          } completionHandler: {
            Task { @MainActor in
              panel.parent?.removeChildWindow(panel)
              panel.close()
            }
          }
        }
      }
    }
  }
  // Block background scrolling for both inspectors and sheet-based task editors.
  struct MacTaskBackgroundScrollLock: NSViewRepresentable {
    func makeNSView(context: Context) -> TaskScrollLockView { TaskScrollLockView() }
    func updateNSView(_ view: TaskScrollLockView, context: Context) {}
    static func dismantleNSView(_ view: TaskScrollLockView, coordinator: ()) { view.stop() }
  }
  final class TaskScrollLockView: NSView {
    private var monitor: Any?
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stop()
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe]) { [weak self] event in
        guard let editorWindow = self?.window, let targetWindow = event.window else { return event }
        var ancestor = editorWindow.sheetParent ?? editorWindow.parent
        while let window = ancestor {
          if targetWindow === window { return nil }
          ancestor = window.sheetParent ?? window.parent
        }
        return event
      }
    }
    func stop() {
      if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
  }
  private final class InspectorHostingView<Content: View>: NSHostingView<Content> {
    var centered = false
    var arrowOnLeft = false
    var arrowY: CGFloat = 0
    override var isOpaque: Bool { false }
    override func layout() {
      super.layout()
      guard let layer else { return }
      layer.backgroundColor = NSColor.clear.cgColor
      // Mask the actual hosting layer, including AppKit/Glass backing layers.
      // A transparent window alone does not exclude those layers outside the card.
      let arrowWidth: CGFloat = centered ? 0 : 12
      let card = CGRect(x: !centered && arrowOnLeft ? arrowWidth : 0, y: 0,
        width: max(0, bounds.width - arrowWidth), height: bounds.height)
      let path = CGMutablePath()
      path.addRoundedRect(in: card, cornerWidth: 20, cornerHeight: 20)
      if !centered {
        let y = layer.isGeometryFlipped ? arrowY : bounds.height - arrowY
        let edge = arrowOnLeft ? card.minX : card.maxX
        let tip = arrowOnLeft ? bounds.minX : bounds.maxX
        path.move(to: CGPoint(x: edge, y: y - 11))
        path.addLine(to: CGPoint(x: tip, y: y))
        path.addLine(to: CGPoint(x: edge, y: y + 11))
        path.closeSubpath()
      }
      let mask = CAShapeLayer()
      mask.frame = layer.bounds
      mask.contentsScale = layer.contentsScale
      mask.path = path
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      layer.mask = mask
      CATransaction.commit()
    }
  }
  private final class InspectorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
  }
  private struct InspectorPointer: View {
    let pointsRight: Bool
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
      InspectorArrow(pointsRight: pointsRight).fill(.regularMaterial)
        .overlay {
          if colorScheme == .dark {
            InspectorArrow(pointsRight: pointsRight).fill(.white.opacity(0.10))
            // Outline only the exposed sides, keeping the join with the card seamless.
            GeometryReader { geometry in
              Path { path in
                let edge: CGFloat = pointsRight ? 0 : geometry.size.width
                let tip: CGFloat = pointsRight ? geometry.size.width : 0
                path.move(to: CGPoint(x: edge, y: 0))
                path.addLine(to: CGPoint(x: tip, y: geometry.size.height / 2))
                path.addLine(to: CGPoint(x: edge, y: geometry.size.height))
              }.stroke(.white.opacity(0.22), lineWidth: 0.75)
            }
          }
        }
    }
  }
  private struct InspectorArrow: Shape {
    let pointsRight: Bool
    func path(in rect: CGRect) -> Path {
      Path { path in
        path.move(to: CGPoint(x: pointsRight ? 0 : rect.maxX, y: 0))
        path.addLine(to: CGPoint(x: pointsRight ? rect.maxX : 0, y: rect.midY))
        path.addLine(to: CGPoint(x: pointsRight ? 0 : rect.maxX, y: rect.maxY))
        path.closeSubpath()
      }
    }
  }
#endif
