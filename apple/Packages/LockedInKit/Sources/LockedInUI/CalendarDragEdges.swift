import SwiftUI
import LockedInDomain
import UniformTypeIdentifiers

struct CalendarEdgeStep {
  var period = 0
  var scroll: CGFloat = 0
}

@MainActor final class CalendarDragEdges {
  private var direction = 0
  private var entered: TimeInterval = 0
  private var previous: TimeInterval?
  func reset() { direction = 0; previous = nil }
  func advance(pointer: CGPoint?, viewport: CGRect, canPage: Bool, time: TimeInterval) -> CalendarEdgeStep {
    guard let pointer, viewport.width > 0, viewport.height > 0,
      viewport.insetBy(dx: -32, dy: -80).contains(pointer) else { reset(); return CalendarEdgeStep() }
    let elapsed = min(1.0 / 30, max(0, time - (previous ?? time)))
    previous = time
    var result = CalendarEdgeStep()
    let horizontal = min(54, viewport.width * 0.16)
    let canSwitch = canPage && pointer.y >= viewport.minY - 24 && pointer.y <= viewport.maxY + 24
    let next = !canSwitch ? 0 : pointer.x < viewport.minX + horizontal ? -1 : pointer.x > viewport.maxX - horizontal ? 1 : 0
    if next != direction { direction = next; entered = time }
    if next != 0, time - entered >= 0.55 { result.period = next; entered = time + 0.25 }
    let vertical = min(95, viewport.height * 0.23)
    if pointer.y < viewport.minY + vertical {
      result.scroll = -min(1, max(0, (viewport.minY + vertical - pointer.y) / vertical)) * 780 * elapsed
    } else if pointer.y > viewport.maxY - vertical {
      result.scroll = min(1, max(0, (pointer.y - viewport.maxY + vertical) / vertical)) * 780 * elapsed
    }
    return result
  }
}

struct CalendarFrameReader: ViewModifier {
  var enabled = true
  var changed: (CGRect) -> Void
  func body(content: Content) -> some View {
    content.background {
      GeometryReader { geometry in
        Color.clear.onAppear { if enabled { changed(geometry.frame(in: .global)) } }
          .onChange(of: geometry.frame(in: .global)) { _, frame in
            if enabled { changed(frame) }
          }
          .onChange(of: enabled) { _, active in
            if active { changed(geometry.frame(in: .global)) }
          }
      }.allowsHitTesting(false)
    }
  }
}

struct CalendarTaskDropDelegate: DropDelegate {
  var enabled: Bool
  var hover: (CGPoint) -> Void
  var exit: () -> Void
  var accept: @MainActor (UUID, CGPoint) -> Void
  func validateDrop(info: DropInfo) -> Bool { enabled && info.hasItemsConforming(to: [UTType.text.identifier]) }
  func dropEntered(info: DropInfo) { if enabled { hover(info.location) } }
  func dropUpdated(info: DropInfo) -> DropProposal? {
    guard enabled else { return nil }
    hover(info.location)
    return DropProposal(operation: .move)
  }
  func dropExited(info: DropInfo) { exit() }
  func performDrop(info: DropInfo) -> Bool {
    guard enabled, let provider = info.itemProviders(for: [UTType.text.identifier]).first,
      provider.canLoadObject(ofClass: NSString.self) else { return false }
    let location = info.location
    provider.loadObject(ofClass: NSString.self) { object, _ in
      guard let text = object as? String else { return }
      let id: UUID?
      if case .task(let value) = BoardDragPayload(text: text) { id = value }
      else { id = UUID(uuidString: text) }
      guard let id else { return }
      Task { @MainActor in accept(id, location) }
    }
    exit()
    return true
  }
}
