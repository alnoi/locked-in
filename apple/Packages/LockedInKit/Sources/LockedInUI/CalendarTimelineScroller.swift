import SwiftUI

#if os(macOS)
import AppKit

@MainActor final class CalendarTimelineScroller {
  weak var anchor: NSView?
  func visibleViewport(_ viewport: CGRect, contentFrame: CGRect) -> CGRect {
    guard let anchor, let window = anchor.window,
      let sidebar = BoardSidebarView.views.allObjects.first(where: {
        $0.window === window && $0.enabled && !$0.isHiddenOrHasHiddenAncestor
      }) else { return viewport }
    let sidebarFrame = anchor.convert(sidebar.bounds, from: sidebar)
    let right = contentFrame.minX + sidebarFrame.maxX
    guard right > viewport.minX, contentFrame.minX + sidebarFrame.minX < viewport.maxX else { return viewport }
    return CGRect(x: min(viewport.maxX, right), y: viewport.minY,
      width: max(0, viewport.maxX - right), height: viewport.height)
  }
  func scroll(by amount: CGFloat) -> CGFloat {
    guard let scroll = anchor?.enclosingScrollView, let document = scroll.documentView else { return 0 }
    let clip = scroll.contentView
    let sign: CGFloat = document.isFlipped ? 1 : -1
    let old = clip.bounds.minY
    let maximum = max(document.bounds.minY, document.bounds.maxY - clip.bounds.height)
    let next = min(maximum, max(document.bounds.minY, old + amount * sign))
    guard abs(next - old) > 0.01 else { return 0 }
    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: next))
    scroll.reflectScrolledClipView(clip)
    return (next - old) * sign
  }
}
struct CalendarScrollAnchor: NSViewRepresentable {
  var controller: CalendarTimelineScroller
  func makeNSView(context: Context) -> NSView { let view = NSView(); controller.anchor = view; return view }
  func updateNSView(_ view: NSView, context: Context) { controller.anchor = view }
}
#else
import UIKit

@MainActor final class CalendarTimelineScroller {
  weak var anchor: UIView?
  func visibleViewport(_ viewport: CGRect, contentFrame: CGRect) -> CGRect { viewport }
  func scroll(by amount: CGFloat) -> CGFloat {
    var ancestor = anchor?.superview
    while let view = ancestor {
      if let scroll = view as? UIScrollView {
        let old = scroll.contentOffset.y
        let lower = -scroll.adjustedContentInset.top
        let upper = max(lower, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let next = min(upper, max(lower, old + amount))
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: next), animated: false)
        return next - old
      }
      ancestor = view.superview
    }
    return 0
  }
}
struct CalendarScrollAnchor: UIViewRepresentable {
  var controller: CalendarTimelineScroller
  func makeUIView(context: Context) -> UIView { let view = UIView(); view.isUserInteractionEnabled = false; controller.anchor = view; return view }
  func updateUIView(_ view: UIView, context: Context) { controller.anchor = view }
}
#endif
