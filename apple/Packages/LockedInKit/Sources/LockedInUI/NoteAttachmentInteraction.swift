import Foundation

@MainActor final class NoteAttachmentInteraction {
  private static var active: Set<UUID> = []
  static var isActive: Bool { !active.isEmpty }
  private let id = UUID()
  func begin() { Self.active.insert(id) }
  func end() { Self.active.remove(id) }
}
