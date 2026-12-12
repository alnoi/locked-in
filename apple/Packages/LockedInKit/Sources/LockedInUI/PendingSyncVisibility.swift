import Foundation

struct PendingSyncVisibility {
  static let delay: TimeInterval = 30
  private var firstSeen: [UUID: Date] = [:]
  mutating func update(_ pending: Set<UUID>, at date: Date) {
    firstSeen = firstSeen.filter { pending.contains($0.key) }
    for id in pending where firstSeen[id] == nil { firstSeen[id] = date }
  }
  func visible(at date: Date) -> Set<UUID> {
    Set(firstSeen.filter { date.timeIntervalSince($0.value) >= Self.delay }.map(\.key))
  }
  func nextAppearance(at date: Date) -> TimeInterval? {
    firstSeen.values.map { Self.delay - date.timeIntervalSince($0) }.filter { $0 > 0 }.min()
  }
}
