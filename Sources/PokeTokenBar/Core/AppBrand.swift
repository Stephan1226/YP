import Foundation

/// User-facing identity of this fork (YP — "Your AX Potential Booster").
///
/// YP is an independent fork of chattymin/PokeTokenBar. The Swift module, folders and types keep
/// the `PokeTokenBar` name so upstream changes still cherry-pick cleanly; everything a user sees or
/// that identifies the installed app on disk lives here instead of being repeated as literals.
enum AppBrand {
    static let name = "YP"
    static let subtitle = "Your AX Potential Booster"
    static let bundleID = "io.github.stephan1226.yp"
    static let githubRepo = "Stephan1226/YP"
    static let repoURL = "https://github.com/\(githubRepo)"
    static let websiteURL = "https://stephan1226.github.io/YP/"
    static let caskName = "yp"
    static let urlScheme = "ypbooster"

    /// `~/Library/Application Support/<stateFolderName>` and `~/Library/Logs/<stateFolderName>.log`.
    static let stateFolderName = "YP"

    /// The upstream app this fork was created from. Its saved state is copied on first launch.
    enum Upstream {
        static let bundleID = "io.github.chattymin.poketokenbar"
        static let stateFolderName = "PokeTokenBar"
    }
}
