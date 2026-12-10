import CryptoKit
import Foundation
import LockedInDomain

public actor NoteImageStore {
  public static let shared = NoteImageStore()
  private var memory: [String: Data] = [:]
  public func load(image: NoteImage, commentID: UUID, source: String, repository: HTTPRepository) async throws -> Data {
    if let data = image.data { return data }
    let namespace = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    let key = namespace + ":" + image.id.uuidString
    if let cached = memory[key] { return cached }
    let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("TrackIt/NoteImages/" + namespace, isDirectory: true)
    let file = directory.appendingPathComponent(image.id.uuidString)
    if let cached = try? Data(contentsOf: file), cached.count == image.byteSize {
      if cached.count <= 524288 { memory[key] = cached }; return cached
    }
    let data = try await repository.commentImage(commentID: commentID, imageID: image.id)
    guard data.count == image.byteSize else { throw RequestFailure.invalidAttachment }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try data.write(to: file, options: .atomic)
    if memory.count >= 16 { memory.removeAll(keepingCapacity: true) }
    if data.count <= 524288 { memory[key] = data }
    return data
  }
}
