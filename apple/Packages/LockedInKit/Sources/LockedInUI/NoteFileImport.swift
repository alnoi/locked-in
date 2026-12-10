import Foundation
import LockedInDomain
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct NoteFileImport {
  static func appending(_ attachment: NoteImage, to values: [NoteImage]) throws -> [NoteImage] {
    guard attachment.byteSize <= NoteAttachmentRules.maxBytes else { throw TrackerError.validation("Размер одного файла — до 5 МБ.") }
    let result = values + [attachment]
    try NoteAttachmentRules.validate(result)
    return result
  }
  static func image(_ data: Data, fileName: String = "image.jpg") throws -> NoteImage {
    NoteImage(fileName: fileName, data: try BugReportAttachment.image(data))
  }
  static func file(_ url: URL) throws -> NoteImage {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let resources = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentTypeKey])
    guard resources.isRegularFile == true else { throw TrackerError.validation("Выбери файл. Папку можно прикрепить архивом.") }
    let type = resources.contentType ?? UTType(filenameExtension: url.pathExtension) ?? .data
    let isImage = BugReportAttachment.supportedTypes.contains { type.conforms(to: $0) }
    let limit = NoteAttachmentRules.maxBytes
    guard (resources.fileSize ?? 0) <= limit else { throw TrackerError.validation("Размер одного файла — до 5 МБ.") }
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    if isImage {
      return try image(data, fileName: url.deletingPathExtension().lastPathComponent + ".jpg")
    }
    guard data.count <= NoteAttachmentRules.maxBytes else { throw TrackerError.validation("Размер одного файла — до 5 МБ.") }
    return NoteImage(contentType: type.preferredMIMEType ?? "application/octet-stream", fileName: url.lastPathComponent, data: data)
  }
  #if os(macOS)
  private static func fileURLs(_ board: NSPasteboard) -> [URL] {
    if let values = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
      let urls = values.compactMap { ($0 as? NSURL).map { $0 as URL } }.filter(\.isFileURL)
      if !urls.isEmpty { return urls }
    }
    if let paths = board.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
      return paths.map { URL(fileURLWithPath: $0) }
    }
    if let value = board.string(forType: .fileURL), let url = URL(string: value), url.isFileURL { return [url] }
    return []
  }
  static var hasPasteboardAttachment: Bool {
    !fileURLs(.general).isEmpty || NSPasteboard.general.canReadObject(forClasses: [NSImage.self], options: nil)
  }
  static func pasteboard() throws -> [NoteImage] {
    let board = NSPasteboard.general
    let urls = fileURLs(board)
    if !urls.isEmpty {
      guard urls.count <= NoteAttachmentRules.maxCount else { throw TrackerError.validation("В заметку можно прикрепить до 5 файлов.") }
      return try urls.map(file)
    }
    if let data = board.data(forType: .png) { return [try image(data)] }
    if let picture = NSImage(pasteboard: board), let data = picture.tiffRepresentation {
      return [try image(data)]
    }
    throw RequestFailure.invalidAttachment
  }
  #else
  static func pasteboard() throws -> [NoteImage] {
    if let url = UIPasteboard.general.url, url.isFileURL { return [try file(url)] }
    if let picture = UIPasteboard.general.image, let data = picture.pngData() { return [try image(data)] }
    throw RequestFailure.invalidAttachment
  }
  #endif
  static func provider(_ provider: NSItemProvider) async throws -> NoteImage {
    if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      return try await withCheckedThrowingContinuation { continuation in
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
          let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
            ?? (item as? String).flatMap(URL.init(string:))
          guard let url, url.isFileURL else { continuation.resume(throwing: error ?? RequestFailure.invalidAttachment); return }
          continuation.resume(with: Result { try file(url) })
        }
      }
    }
    if provider.registeredTypeIdentifiers.contains(where: { UTType($0)?.conforms(to: .image) == true }) {
      return NoteImage(data: try await BugReportAttachment.provider(provider))
    }
    guard let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .data) == true }) else {
      throw RequestFailure.invalidAttachment
    }
    return try await withCheckedThrowingContinuation { continuation in
      provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
        guard let url else { continuation.resume(throwing: error ?? RequestFailure.invalidAttachment); return }
        continuation.resume(with: Result { try file(url) })
      }
    }
  }
}
