import SwiftUI

struct ReorderSourceAppearance: ViewModifier {
  var active: Bool
  func body(content: Content) -> some View {
    content.opacity(active ? 0.18 : 1)
  }
}

struct ReorderDragSource: ViewModifier {
  @Environment(\.isReorderPreview) private var isPreview
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.locale) private var locale
  @Environment(\.font) private var font
  @Environment(\.mergedTaskCard) private var mergedCard
  var id: UUID
  var provider: () -> NSItemProvider
  var enabled = true
  var preview: AnyView
  @ViewBuilder func body(content: Content) -> some View {
    if enabled && !isPreview {
    #if os(macOS)
      content.background {
        GeometryReader { geometry in
          LandingDragBridge(id: id, layoutFrame: geometry.frame(in: .global),
            colorScheme: colorScheme,
            preview: AnyView(preview
              .environment(\.colorScheme, colorScheme).environment(\.locale, locale)
              .environment(\.font, font).environment(\.mergedTaskCard, mergedCard)
              .trackItAccent()), provider: provider)
        }
      }
      .contentShape(Rectangle())
      .onContinuousHover { phase in LandingDragView.track(id: id, phase: phase) }
    #else
      content.contentShape(Rectangle()).onDrag(provider)
    #endif
    } else { content }
  }
}

#if os(macOS)
import AppKit

private struct LandingDragBridge: NSViewRepresentable {
  var id: UUID
  var layoutFrame: CGRect
  var colorScheme: ColorScheme
  var preview: AnyView
  var provider: () -> NSItemProvider
  func makeNSView(context: Context) -> LandingDragView { LandingDragView() }
  func updateNSView(_ view: LandingDragView, context: Context) {
    view.id = id
    view.updateGeometry(layoutFrame)
    view.colorScheme = colorScheme
    view.preview = preview
    view.provider = provider
  }
}

/// Uses the same native payload as other drop targets, then lands the preview at the
/// source view's new layout position rather than letting the system image disappear.
final class LandingDragView: NSView, NSDraggingSource {
  private static let candidates = NSHashTable<LandingDragView>.weakObjects()
  private static var active: LandingDragView?
  private(set) static var isDragging = false
  private var landingTargetID: UUID?
  static func redirectLanding(to id: UUID) { active?.landingTargetID = id }
  private static weak var pressed: LandingDragView?
  private static var downPoint = NSPoint.zero
  private var monitor: Any?
  var id: UUID?
  private var draggedID: UUID?
  private var pointerInside = false
  private var layoutFrame = CGRect.zero
  private var screenFrame = CGRect.zero
  static func track(id: UUID, phase: HoverPhase) {
    guard let view = candidates.allObjects.first(where: { $0.id == id }) else { return }
    switch phase {
    case .active(let location):
      view.pointerInside = true
      let mouse = NSEvent.mouseLocation
      view.screenFrame = NSRect(x: mouse.x - location.x,
        y: mouse.y + location.y - view.layoutFrame.height,
        width: view.layoutFrame.width, height: view.layoutFrame.height)
    case .ended: view.pointerInside = false
    }
  }
  func updateGeometry(_ frame: CGRect) {
    if !screenFrame.isEmpty {
      screenFrame.origin.x += frame.minX - layoutFrame.minX
      screenFrame.origin.y -= frame.minY - layoutFrame.minY
      screenFrame.size = frame.size
    }
    layoutFrame = frame
  }
  var provider: (() -> NSItemProvider)?
  private var retainedProvider: NSItemProvider?
  private var previewPanel: NSPanel?
  private let previewScale: CGFloat = 0.72
  var colorScheme: ColorScheme = .dark
  private var previewPadding: CGFloat = 0
  private var grabOffset = NSPoint.zero
  private var originalFrame = NSRect.zero
  private var previewSize = CGSize.zero
  private var previewHeightLimit: CGFloat = 560
  var preview: AnyView?
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    Self.candidates.remove(self)
    guard window != nil else { return }
    Self.candidates.add(self)
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
      MainActor.assumeIsolated {
        guard let self else { return event }
        return self.handle(event)
      }
    }
  }
  deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
  private func previewImage() -> NSImage? {
    guard let preview, screenFrame.width > 1, screenFrame.height > 1 else { return nil }
    let maximumHeight = min(560, (window?.screen?.visibleFrame.height ?? 800) * 0.75)
    let size = CGSize(width: screenFrame.width, height: min(screenFrame.height, maximumHeight))
    let renderer = ImageRenderer(content: ReorderPreviewCanvas(content: preview, size: size))
    renderer.scale = window?.backingScaleFactor ?? 2
    renderer.proposedSize = ProposedViewSize(size)
    guard let image = renderer.nsImage else { return nil }
    image.size = size
    previewHeightLimit = maximumHeight
    return image
  }
  private func handle(_ event: NSEvent) -> NSEvent? {
    guard let window, event.window === window else { return event }
    if event.type == .leftMouseDown {
      let point = event.locationInWindow
      let hit = Self.candidates.allObjects.filter {
        $0.window === window && !$0.isHiddenOrHasHiddenAncestor
          && $0.pointerInside && $0.screenFrame.contains(NSEvent.mouseLocation)
      }.min { $0.layoutFrame.width * $0.layoutFrame.height < $1.layoutFrame.width * $1.layoutFrame.height }
      Self.pressed = hit
      Self.downPoint = point
    } else if event.type == .leftMouseUp {
      Self.pressed = nil
    } else if Self.pressed === self {
      let point = event.locationInWindow
      guard hypot(point.x - Self.downPoint.x, point.y - Self.downPoint.y) > 5,
        let image = previewImage(), let provider = provider?()
      else { return event }
      Self.pressed = nil
      landingTargetID = nil
      Self.active = self
      Self.isDragging = true
      draggedID = id
      retainedProvider = provider
      originalFrame = screenFrame
      previewSize = image.size
      let down = window.convertPoint(toScreen: Self.downPoint)
      let fromTop = originalFrame.maxY - down.y
      grabOffset = NSPoint(x: down.x - originalFrame.minX,
        y: previewSize.height == originalFrame.height
          ? down.y - originalFrame.minY
          : previewSize.height - min(max(fromTop, 12), previewSize.height - 12))
      guard let payload = provider as? ListDragProvider else { return event }
      let writer: NSPasteboardWriting
      if let typeIdentifier = payload.typeIdentifier {
        let boardItem = NSPasteboardItem()
        boardItem.setString(payload.text, forType: NSPasteboard.PasteboardType(typeIdentifier))
        writer = boardItem
      } else { writer = payload.text as NSString }
      let item = NSDraggingItem(pasteboardWriter: writer)
      let localFrame = convert(window.convertFromScreen(originalFrame), from: nil)
      // The native session carries only the payload. Its destination animation is invisible.
      item.setDraggingFrame(localFrame, contents: NSImage(size: originalFrame.size))
      showPreview(image, at: window.convertPoint(toScreen: point))
      let session = beginDraggingSession(with: [item], event: event, source: self)
      session.animatesToStartingPositionsOnCancelOrFail = false
      return nil
    }
    return event
  }
  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .move }
  private func previewFrame(at point: NSPoint) -> NSRect {
    NSRect(x: point.x - grabOffset.x * previewScale,
           y: point.y - grabOffset.y * previewScale,
           width: previewSize.width * previewScale,
           height: previewSize.height * previewScale)
      .insetBy(dx: -previewPadding, dy: -previewPadding)
  }
  private func showPreview(_ image: NSImage, at point: NSPoint) {
    let dark = colorScheme == .dark
    previewPadding = dark ? 0 : 14
    let frame = previewFrame(at: point)
    let panel = NSPanel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.ignoresMouseEvents = true
    panel.level = .floating
    panel.hasShadow = dark
    panel.alphaValue = 0.65
    let imageView = NSImageView(frame: NSRect(origin: .zero, size: frame.size)
      .insetBy(dx: previewPadding, dy: previewPadding))
    imageView.autoresizingMask = [.width, .height]
    let dimming = dark ? 0.24 : 0.03
    let dimmedImage = NSImage(size: image.size, flipped: false) { rect in
      image.draw(in: rect)
      NSColor.black.withAlphaComponent(dimming).setFill()
      rect.fill(using: .sourceAtop)
      return true
    }
    imageView.image = dimmedImage
    imageView.imageScaling = .scaleAxesIndependently
    if dark {
      panel.contentView = imageView
    } else {
      // A transparent gutter lets the light preview draw a soft shadow without
      // changing the image's position, size, or landing animation.
      let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
      container.wantsLayer = true
      container.layer?.backgroundColor = NSColor.clear.cgColor
      container.layer?.masksToBounds = false
      imageView.wantsLayer = true
      imageView.layer?.masksToBounds = false
      imageView.layer?.shadowColor = NSColor.black.cgColor
      imageView.layer?.shadowOpacity = 0.10
      imageView.layer?.shadowRadius = 8
      imageView.layer?.shadowOffset = CGSize(width: 0, height: -2)
      container.addSubview(imageView)
      panel.contentView = container
    }
    previewPanel = panel
    panel.orderFrontRegardless()
  }
  func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
    previewPanel?.setFrame(previewFrame(at: screenPoint), display: true)
  }
  func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
    Self.isDragging = false
    guard let panel = previewPanel else { retainedProvider = nil; Self.active = nil; return }
    panel.setFrame(previewFrame(at: screenPoint), display: true)
    if operation.isEmpty { (retainedProvider as? ListDragProvider)?.finish() }
    DispatchQueue.main.async { [self, panel] in
      let destination = Self.candidates.allObjects.first {
        $0.id == (landingTargetID ?? draggedID) && $0.window != nil && !$0.isHiddenOrHasHiddenAncestor
      }
      destination?.window?.contentView?.layoutSubtreeIfNeeded()
      let layoutFrame = destination.map { $0.screenFrame }
      let validFrame = layoutFrame.flatMap { frame in
        frame.width > 1 && frame.height > 1 ? frame : nil
      } ?? originalFrame
      // Anchor the full column at its top edge, even if layout is still interpolating.
      let height = min(validFrame.height, previewHeightLimit)
      let target = NSRect(x: validFrame.minX, y: validFrame.maxY - height,
        width: validFrame.width, height: height)
        .insetBy(dx: -previewPadding, dy: -previewPadding)
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.08
        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
        panel.animator().setFrame(target, display: true)
        panel.animator().alphaValue = 1
      } completionHandler: { [self, panel] in
        panel.orderOut(nil)
        (retainedProvider as? ListDragProvider)?.finish()
        retainedProvider = nil
        previewPanel = nil
        Self.active = nil
      }
    }
  }
}
#endif
