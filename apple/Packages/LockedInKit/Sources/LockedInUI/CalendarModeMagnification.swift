import SwiftUI

struct CalendarModeMagnification: ViewModifier {
  var enabled: Bool
  var zoomIn: () -> Void
  var zoomOut: () -> Void
  #if os(macOS)
  @GestureState private var tracking = false
  @State private var switched = false
  #endif

  func body(content: Content) -> some View {
    #if os(macOS)
    content.simultaneousGesture(MagnifyGesture(minimumScaleDelta: 0.02)
      .updating($tracking) { _, active, _ in active = true }
      .onChanged { value in
        guard enabled, !switched else { return }
        if value.magnification >= 1.15 {
          switched = true
          zoomIn()
        } else if value.magnification <= 0.85 {
          switched = true
          zoomOut()
        }
      }
      .onEnded { _ in switched = false })
      .onChange(of: tracking) { _, active in if !active { switched = false } }
    #else
    content
    #endif
  }
}
