import XCTest
@testable import PokeTokenBar

/// YP is a fork: a PokeTokenBar user must keep their Pokédex and settings on first launch,
/// and the upstream app (possibly still installed) must keep its own copy.
final class UpstreamMigrationTests: XCTestCase {
    private var base: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        base = fm.temporaryDirectory.appendingPathComponent("UpstreamMigrationTests-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: base)
    }

    private func makeFolder(_ name: String, file: String = UpstreamMigration.stateMarkerFileName, contents: String) throws {
        let dir = base.appendingPathComponent(name)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try contents.write(to: dir.appendingPathComponent(file), atomically: true, encoding: .utf8)
    }

    private func read(_ folder: String, _ file: String = UpstreamMigration.stateMarkerFileName) -> String? {
        try? String(contentsOf: base.appendingPathComponent(folder).appendingPathComponent(file), encoding: .utf8)
    }

    func testCopiesUpstreamStateAndLeavesTheOriginalInPlace() throws {
        try makeFolder("PokeTokenBar", contents: "upstream")
        let source = UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm)
        XCTAssertEqual(source?.lastPathComponent, "PokeTokenBar")
        XCTAssertEqual(read("YP"), "upstream")
        XCTAssertEqual(read("PokeTokenBar"), "upstream", "copy, never move: the upstream app may still run")
    }

    func testExistingYPStateIsNeverOverwritten() throws {
        try makeFolder("PokeTokenBar", contents: "upstream")
        try makeFolder("YP", contents: "yp")
        XCTAssertNil(UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm))
        XCTAssertEqual(read("YP"), "yp")
    }

    /// `swift test`/`swift run` and lazy caches create `YP/` with caches only. That must not count
    /// as "already migrated" — it silently dropped the maintainer's progress before this fix.
    func testCacheOnlyYPFolderStillImportsTheSaveAndKeepsItsCaches() throws {
        try makeFolder("PokeTokenBar", contents: "upstream")
        try "upstream-sprite".write(to: base.appendingPathComponent("PokeTokenBar/sprites.bin"),
                                    atomically: true, encoding: .utf8)
        try makeFolder("YP", file: "sprites.bin", contents: "yp-sprite")

        let source = UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm)
        XCTAssertEqual(source?.lastPathComponent, "PokeTokenBar")
        XCTAssertEqual(read("YP"), "upstream", "the save is imported into the cache-only folder")
        XCTAssertEqual(read("YP", "sprites.bin"), "yp-sprite", "existing YP files are kept")
        XCTAssertEqual(read("PokeTokenBar"), "upstream")
    }

    func testPrefersPokeTokenBarOverTheOlderTokenMacFolder() throws {
        try makeFolder("TokenMac", contents: "tokenmac")
        try makeFolder("PokeTokenBar", contents: "upstream")
        UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm)
        XCTAssertEqual(read("YP"), "upstream")
    }

    func testFallsBackToTokenMacWhenItIsTheOnlyLegacyState() throws {
        try makeFolder("TokenMac", contents: "tokenmac")
        UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm)
        XCTAssertEqual(read("YP"), "tokenmac")
    }

    func testLegacyFileWithTheFolderNameIsIgnored() throws {
        try "not a folder".write(to: base.appendingPathComponent("PokeTokenBar"), atomically: true, encoding: .utf8)
        XCTAssertNil(UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm))
        XCTAssertFalse(fm.fileExists(atPath: base.appendingPathComponent("YP").path))
    }

    func testFreshInstallCreatesNothing() {
        XCTAssertNil(UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm))
        XCTAssertFalse(fm.fileExists(atPath: base.appendingPathComponent("YP").path))
    }

    func testFailedCopyLeavesNoPartialYPFolderAndKeepsTheSource() throws {
        try makeFolder("PokeTokenBar", contents: "upstream")
        let locked = base.appendingPathComponent("PokeTokenBar").appendingPathComponent("locked.json")
        try "secret".write(to: locked, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path) }

        XCTAssertNil(UpstreamMigration.copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm))
        XCTAssertFalse(fm.fileExists(atPath: base.appendingPathComponent("YP").path), "no half-migrated YP folder")
        XCTAssertEqual(read("PokeTokenBar"), "upstream")
    }

    // MARK: Preferences

    private func makeDefaults() -> UserDefaults {
        let suite = "UpstreamMigrationTests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }

    func testImportsUpstreamSettingsWithoutOverwritingYPSettings() {
        let defaults = makeDefaults()
        defaults.set("ko", forKey: "language")
        let count = UpstreamMigration.importDefaultsIfNeeded(
            into: defaults, upstream: ["language": "en", "companionNotifications": false])
        XCTAssertEqual(count, 1)
        XCTAssertEqual(defaults.string(forKey: "language"), "ko")
        XCTAssertEqual(defaults.object(forKey: "companionNotifications") as? Bool, false)
    }

    func testSkippedUpstreamUpdateVersionIsNotImported() {
        let defaults = makeDefaults()
        UpstreamMigration.importDefaultsIfNeeded(
            into: defaults, upstream: [UpdateChecker.skippedVersionKey: "3.0.0", "language": "en"])
        XCTAssertNil(defaults.object(forKey: UpdateChecker.skippedVersionKey))
        XCTAssertEqual(defaults.string(forKey: "language"), "en")
    }

    func testImportRunsOnlyOnce() {
        let defaults = makeDefaults()
        UpstreamMigration.importDefaultsIfNeeded(into: defaults, upstream: ["a": 1])
        defaults.removeObject(forKey: "a")   // the user cleared it after the import
        XCTAssertEqual(UpstreamMigration.importDefaultsIfNeeded(into: defaults, upstream: ["a": 1]), 0)
        XCTAssertNil(defaults.object(forKey: "a"))
    }

    func testMissingUpstreamDomainStillMarksTheImportDone() {
        let defaults = makeDefaults()
        XCTAssertEqual(UpstreamMigration.importDefaultsIfNeeded(into: defaults, upstream: nil), 0)
        XCTAssertTrue(defaults.bool(forKey: UpstreamMigration.defaultsImportedKey))
    }
}
