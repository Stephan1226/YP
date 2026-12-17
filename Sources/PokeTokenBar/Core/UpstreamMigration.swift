import Foundation

/// First-launch import of the state a user built up in the app YP was forked from.
///
/// YP has its own bundle ID and Application Support folder, so without this a PokeTokenBar user
/// would start over with an empty Pokédex. Everything is **copied**, never moved: the upstream app
/// may still be installed and must keep working.
enum UpstreamMigration {
    /// Older folders first-match-wins: PokeTokenBar itself was once named TokenMac.
    static let legacyStateFolderNames = [AppBrand.Upstream.stateFolderName, "TokenMac"]
    static let defaultsImportedKey = "importedUpstreamDefaults"
    /// Upstream keys that must not carry over. A version the user skipped upstream says nothing about
    /// YP's releases, which share the numbering space.
    static let excludedDefaultsKeys: Set<String> = [UpdateChecker.skippedVersionKey]

    /// Copies the newest legacy state folder into `<base>/YP` when YP has no state yet.
    /// Returns the folder that was copied, if any.
    @discardableResult
    static func copyStateFolderIfNeeded(
        applicationSupport base: URL,
        fileManager fm: FileManager = .default
    ) -> URL? {
        let target = base.appendingPathComponent(AppBrand.stateFolderName)
        guard !fm.fileExists(atPath: target.path) else { return nil }
        for name in legacyStateFolderNames {
            let source = base.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            do {
                try fm.copyItem(at: source, to: target)
                return source
            } catch {
                // Remove a partial copy so YP starts clean instead of half-migrated. The stores create a
                // fresh YP folder later in this launch, so the import is not retried: keep the reason.
                try? fm.removeItem(at: target)
                AppLog.write("migration: copying \(name) failed: \(error.localizedDescription)")
                return nil
            }
        }
        return nil
    }

    /// Copies upstream preferences into `defaults` once. Keys YP already has are kept, so a
    /// setting changed before the import (or after it) is never overwritten.
    @discardableResult
    static func importDefaultsIfNeeded(into defaults: UserDefaults, upstream: [String: Any]?) -> Int {
        guard !defaults.bool(forKey: defaultsImportedKey) else { return 0 }
        defaults.set(true, forKey: defaultsImportedKey)
        guard let upstream else { return 0 }
        var imported = 0
        for (key, value) in upstream
        where defaults.object(forKey: key) == nil && !excludedDefaultsKeys.contains(key) {
            defaults.set(value, forKey: key)
            imported += 1
        }
        return imported
    }

    /// Production entry point. Runs before any store reads its state.
    static func runAtLaunch() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if let source = copyStateFolderIfNeeded(applicationSupport: base, fileManager: fm) {
            AppLog.write("migration: copied state from \(source.lastPathComponent)")
        }
        // Only the real YP bundle owns the standard domain; `swift run`/tests must not import.
        guard AppEnv.isBundledApp, Bundle.main.bundleIdentifier == AppBrand.bundleID else { return }
        let upstream = UserDefaults.standard.persistentDomain(forName: AppBrand.Upstream.bundleID)
        let count = importDefaultsIfNeeded(into: .standard, upstream: upstream)
        if count > 0 { AppLog.write("migration: imported \(count) upstream settings") }
    }
}
