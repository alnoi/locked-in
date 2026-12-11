#if os(macOS)
import AppKit

@MainActor
enum MacOutsideClickPolicy {
  static func shouldDismiss(_ event: NSEvent, window: NSWindow) -> Bool {
    guard window.isOnActiveSpace, let screen = window.screen,
      screen.frame.contains(NSEvent.mouseLocation) else { return false }
    guard let event = event.cgEvent else { return false }
    let targetPID = pid_t(event.getIntegerValueField(.eventTargetUnixProcessID))
    if NSRunningApplication(processIdentifier: targetPID)?.bundleIdentifier == "com.apple.dock" { return false }
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    if let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
      for info in windows {
        guard let bounds = info[kCGWindowBounds as String] as? [String: Any],
          let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), frame.contains(event.location),
          let alpha = info[kCGWindowAlpha as String] as? NSNumber, alpha.doubleValue > 0,
          let owner = info[kCGWindowOwnerPID as String] as? NSNumber else { continue }
        return NSRunningApplication(processIdentifier: owner.int32Value)?.bundleIdentifier != "com.apple.dock"
      }
    }
    return true
  }
}
#endif
