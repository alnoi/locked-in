import Foundation

public struct NoteImage: Codable, Hashable, Identifiable, Sendable {
  public var id: UUID
  public var contentType: String
  public var fileName: String
  public var byteSize: Int
  public var data: Data?
  public var isPreviewImage: Bool { contentType == "image/jpeg" || contentType == "image/png" }
  public init(id: UUID = UUID(), contentType: String = "image/jpeg", fileName: String = "image.jpg", data: Data) {
    self.id = id; self.contentType = contentType; self.fileName = fileName
    byteSize = data.count; self.data = data
  }
}

public enum NoteAttachmentRules {
  public static let maxCount = 5
  public static let maxBytes = 5 * 1024 * 1024
  public static let maxStoredBytes = 10 * 1024 * 1024
  public static let maxTotalBytes = 25 * 1024 * 1024
  public static func validate(_ values: [NoteImage]) throws {
    guard values.count <= maxCount else { throw TrackerError.validation("В заметку можно прикрепить до 5 файлов.") }
    guard values.allSatisfy({ $0.byteSize >= 0 && $0.byteSize <= maxStoredBytes }) else {
      throw TrackerError.validation("Размер одного файла — до 5 МБ.")
    }
    guard values.reduce(0, { $0 + $1.byteSize }) <= maxTotalBytes else {
      throw TrackerError.validation("Общий размер файлов в заметке — до 25 МБ.")
    }
  }
}
