#if os(macOS)
import AppKit
import CryptoKit
import OSLog

@MainActor enum MacInstallationCompletion {
  private static var attempted = false
  private static let logger = Logger(subsystem: "com.alan.planner", category: "installation")
  static func finishIfInstalled() async {
    let app = Bundle.main.bundleURL.resolvingSymlinksInPath()
    let directory = app.deletingLastPathComponent().standardizedFileURL
    let allowed = [URL(fileURLWithPath: "/Applications", isDirectory: true),
      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)]
    guard !attempted, allowed.contains(where: { $0.standardizedFileURL == directory }),
      let identifier = Bundle.main.bundleIdentifier, let executable = Bundle.main.executableURL?.lastPathComponent else { return }
    attempted = true
    do {
      let candidates = try await Task.detached(priority: .utility) {
        try installerVolumes(matching: app, identifier: identifier, executable: executable)
      }.value
      for volume in candidates {
        do { try NSWorkspace.shared.unmountAndEjectDevice(at: volume) }
        catch { logger.notice("Installer image remains mounted: \(error.localizedDescription, privacy: .private)") }
      }
    } catch { logger.notice("Installer cleanup unavailable: \(error.localizedDescription, privacy: .private)") }
  }
  private nonisolated static func installerVolumes(matching app: URL, identifier: String, executable: String) throws -> [URL] {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
    process.arguments = ["info", "-plist"]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
    guard let root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
      let images = root["images"] as? [[String: Any]] else { return [] }
    let executableHash = try checksum(app.appendingPathComponent("Contents/MacOS/" + executable))
    let sealHash = try checksum(app.appendingPathComponent("Contents/_CodeSignature/CodeResources"))
    var matches: [URL] = []
    for image in images {
      guard let entities = image["system-entities"] as? [[String: Any]] else { continue }
      for entity in entities {
        guard let path = entity["mount-point"] as? String else { continue }
        let volume = URL(fileURLWithPath: path, isDirectory: true)
        guard try volume.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly == true else { continue }
        let marker = volume.appendingPathComponent(".trackit-installer.json")
        guard FileManager.default.fileExists(atPath: marker.path),
          let size = try marker.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 4096 else { continue }
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: marker))
        guard manifest.bundleID == identifier, manifest.executableSHA256 == executableHash,
          manifest.codeSealSHA256 == sealHash else { continue }
        let packaged = volume.appendingPathComponent("TrackIt.app", isDirectory: true)
        guard try checksum(packaged.appendingPathComponent("Contents/MacOS/" + executable)) == executableHash,
          try checksum(packaged.appendingPathComponent("Contents/_CodeSignature/CodeResources")) == sealHash else { continue }
        matches.append(volume)
      }
    }
    return matches
  }
  private nonisolated static func checksum(_ url: URL) throws -> String {
    SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
  }
  private struct Manifest: Decodable {
    var bundleID: String
    var executableSHA256: String
    var codeSealSHA256: String
  }
}
#endif
