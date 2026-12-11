import Foundation
public struct IntegrationTokenStatus: Decodable, Sendable {
  public let exists: Bool
  public let createdAt: Date?
  public init(exists: Bool, createdAt: Date? = nil) { self.exists = exists; self.createdAt = createdAt }
}
public struct IssuedIntegrationToken: Decodable, Identifiable, Sendable {
  public var id: Date { createdAt }
  public let token: String
  public let createdAt: Date
}
