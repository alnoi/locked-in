import XCTest
@testable import LockedInData

final class ConnectionSettingsTests: XCTestCase {
  func testCodeConfiguredServerIgnoresLegacyAddressPreference() {
    let suite = "ConnectionSettingsTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("http://127.0.0.1:19999", forKey: "serverAddress")
    let settings = ConnectionSettings.read(defaults: defaults, environment: [:])
    XCTAssertEqual(settings.serverAddress, ConnectionSettings.defaultServerAddress)
  }

  func testDevelopmentEnvironmentOverridesCodeAndIgnoresLegacyPreference() throws {
    let suite = "ConnectionSettingsTests." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("http://127.0.0.1:19999", forKey: "serverAddress")
    let settings = ConnectionSettings.read(defaults: defaults, environment: ["LOCKED_IN_SERVER_URL": "http://127.0.0.1:8080"])
    XCTAssertEqual(try settings.validatedURL().absoluteString, "http://127.0.0.1:8080")
    XCTAssertEqual(settings.mode, .server)
    settings.save(defaults: defaults)
    XCTAssertEqual(defaults.string(forKey: "serverAddress"), "http://127.0.0.1:19999")
  }
}
