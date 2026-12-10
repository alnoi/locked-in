import SwiftUI

struct CalendarMonthSection: Identifiable, Equatable {
  var id: Date
  var minY: CGFloat
  var height: CGFloat
  var maxY: CGFloat { minY + height }
}

#if os(macOS)
import AppKit

struct CalendarMonthScrollObserver: NSViewRepresentable {
  var sections: [CalendarMonthSection]
  var viewportHeight: CGFloat
  var navigationID: UUID
  var preservePosition: Bool
  var zooming: Bool
  var changed: (CGRect) -> Void

  func makeNSView(context: Context) -> MonthScrollObserverView { MonthScrollObserverView() }
  func updateNSView(_ view: MonthScrollObserverView, context: Context) {
    view.configure(sections: sections, navigationID: navigationID, preservePosition: preservePosition, zooming: zooming, changed: changed)
  }
  static func dismantleNSView(_ view: MonthScrollObserverView, coordinator: ()) { view.disconnect() }
}

final class MonthScrollObserverView: NSView {
  private var sections: [CalendarMonthSection] = []
  private var navigationID: UUID?
  private var preservingPosition = false
  private var forceReport = true
  private var changed: ((CGRect) -> Void)?
  private weak var observedScroll: NSScrollView?
  private var observer: NSObjectProtocol?
  private struct Anchor {
    var sectionID: Date
    var fraction: CGFloat
  }
  private var anchor: Anchor?
  private var zooming = false
  private var lastViewport: CGRect?
  private var scheduled = false
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func configure(sections next: [CalendarMonthSection], navigationID: UUID,
    preservePosition: Bool, zooming: Bool, changed: @escaping (CGRect) -> Void) {
    let geometryChanged = next != sections
    let navigationChanged = self.navigationID != navigationID
    let zoomChanged = self.zooming != zooming
    let preservationChanged = preservingPosition != preservePosition
    if !preservePosition || navigationChanged {
      anchor = nil
    } else if (zooming && !self.zooming) || (geometryChanged && anchor == nil) {
      // Capture once, then resolve the same point against every new layout.
      // Never accumulate corrections from intermediate resize frames.
      if let top = lastViewport?.minY,
        let section = sections.last(where: { $0.minY <= top }) ?? sections.first {
        anchor = Anchor(sectionID: section.id, fraction: (top - section.minY) / section.height)
      }
    }
    self.navigationID = navigationID
    self.zooming = zooming
    preservingPosition = preservePosition
    sections = next
    self.changed = changed
    if geometryChanged || navigationChanged || zoomChanged || preservationChanged {
      forceReport = true
      applyAnchorAfterLayout()
      if geometryChanged { needsLayout = true }
      scheduleReport()
    }
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    if window == nil { disconnect() } else { scheduleReport() }
  }
  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    applyAnchorAfterLayout()
  }
  override func layout() {
    super.layout()
    applyAnchorAfterLayout()
    scheduleReport()
  }
  func disconnect() {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil; observedScroll = nil
  }
  deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

  private func scheduleReport() {
    guard !scheduled else { return }
    scheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scheduled = false
      self.report()
    }
  }
  private var applyingAnchor = false
  private func applyAnchorAfterLayout() {
    guard !applyingAnchor, window != nil, let scroll = enclosingScrollView else { return }
    applyingAnchor = true
    defer { applyingAnchor = false }
    if let anchor, let section = sections.first(where: { $0.id == anchor.sectionID }),
      let document = scroll.documentView {
      // Apply before presentation in the same layout pass as the row resize.
      // The asynchronous callback below only reports visibility; it never scrolls.
      let expectedHeight = (sections.last?.maxY ?? 0) + 8
      guard abs(bounds.height - expectedHeight) < 2 else { return }
      let clip = scroll.contentView
      let top = convert(clip.bounds, from: clip).minY
      let target = section.minY + anchor.fraction * section.height
      let sign: CGFloat = document.isFlipped ? 1 : -1
      let upper = max(document.bounds.minY, document.bounds.maxY - clip.bounds.height)
      let y = min(upper, max(document.bounds.minY, clip.bounds.minY + (target - top) * sign))
      if abs(y - clip.bounds.minY) > 0.25 {
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
      }
      if !zooming { self.anchor = nil }
    }
  }
  private func report() {
    guard window != nil, let scroll = enclosingScrollView else { return }
    if observedScroll !== scroll {
      disconnect()
      observedScroll = scroll
      forceReport = true
      scroll.contentView.postsBoundsChangedNotifications = true
      observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
        object: scroll.contentView, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.scheduleReport() }
      }
    }
    let viewport = convert(scroll.contentView.bounds, from: scroll.contentView)
    guard forceReport || viewport != lastViewport else { return }
    forceReport = false
    lastViewport = viewport
    changed?(viewport)
  }
}
#else
struct CalendarMonthScrollObserver: View {
  var sections: [CalendarMonthSection]
  var viewportHeight: CGFloat
  var navigationID: UUID
  var preservePosition: Bool
  var zooming: Bool
  var changed: (CGRect) -> Void
  var body: some View {
    GeometryReader { geometry in
      let frame = geometry.frame(in: .named("trackit.month-scroll"))
      Color.clear.onAppear { report(frame) }
        .onChange(of: frame) { _, value in report(value) }
    }
  }
  private func report(_ frame: CGRect) {
    changed(CGRect(x: 0, y: -frame.minY, width: frame.width, height: viewportHeight))
  }
}
#endif
