import XCTest
@testable import PokeTokenBar

/// `scripts/build-app.sh` writes the Info.plist (bundle ID, URL scheme, login agent label) as shell
/// literals. They must match `AppBrand`, or the app would register a scheme or ID that its own
/// code does not answer to.
final class AppBrandTests: XCTestCase {
    private func buildScript() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
    }

    func testBuildScriptMatchesAppBrand() throws {
        let script = try buildScript()
        XCTAssertTrue(script.contains("APP_NAME=\"\(AppBrand.name)\""))
        XCTAssertTrue(script.contains("BUNDLE_ID=\"\(AppBrand.bundleID)\""))
        XCTAssertTrue(script.contains("URL_SCHEME=\"\(AppBrand.urlScheme)\""))
        XCTAssertEqual(AgentActivityEvent.scheme, AppBrand.urlScheme)
    }

    /// Sharing any upstream identifier lets YP and PokeTokenBar act on each other's registrations
    /// (login agent, URL scheme, defaults domain) when both are installed.
    func testBuildScriptDoesNotReuseUpstreamIdentifiers() throws {
        let script = try buildScript()
        XCTAssertFalse(script.contains(AppBrand.Upstream.bundleID))
        XCTAssertFalse(script.contains("<string>poketokenbar</string>"))
        XCTAssertNotEqual(AppBrand.bundleID, AppBrand.Upstream.bundleID)
    }
}
