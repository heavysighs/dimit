import Foundation

/// Mojave port: upstream used SMAppService.mainApp (macOS 13+), which
/// does not exist on 10.14. The Mojave-working equivalent with no helper
/// app and no entitlement is a per-user LaunchAgent plist in
/// ~/Library/LaunchAgents: launchd runs it at login because RunAtLoad
/// is true. The plist itself is the single source of truth (same
/// reasoning as upstream: nothing duplicated in PersistedState).
///
/// Known limit vs SMAppService: the plist stores an absolute path to
/// the executable, so moving the app after enabling breaks the login
/// launch until the toggle is flipped off/on again.
/// refreshPathIfEnabled() (called on every launch) rewrites the path,
/// which self-heals the common "moved to /Applications" case.
enum LaunchAtLogin {
    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Config.bundleID).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try writePlist()
        } else if isEnabled {
            try FileManager.default.removeItem(at: plistURL)
        }
    }

    /// Rewrites the plist with the current executable path if launch at
    /// login is on. Silent on failure: a stale path only means the app
    /// does not auto-launch, which the Settings toggle can fix.
    static func refreshPathIfEnabled() {
        guard isEnabled else { return }
        try? writePlist()
    }

    private static func writePlist() throws {
        guard let executable = Bundle.main.executablePath else {
            throw NSError(domain: Config.bundleID, code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No executable path for this app bundle."])
        }
        let plist: [String: Any] = [
            "Label": Config.bundleID,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            // If the app ever exits on its own at login we do not want
            // launchd respawning it in a loop.
            "KeepAlive": false,
        ]
        let directory = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)
    }

    /// Kept from upstream: used for the "move to Applications" hint
    /// when enabling launch at login fails.
    static var isInApplicationsFolder: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }
}
