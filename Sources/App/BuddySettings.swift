import Foundation

final class BuddySettings {
    static let shared = BuddySettings()

    private let defaults = UserDefaults.standard
    private let launchAgentLabel = "com.kiki.antigravitybuddy"

    private enum Keys {
        static let onlyWhenAntigravityFocused = "onlyWhenAntigravityFocused"
        static let autoShowInAntigravity = "autoShowInAntigravity"
        static let popOnStatusChange = "popOnStatusChange"
        static let playSoundOnDone = "playSoundOnDone"
        static let runSlashImmediately = "runSlashImmediately"
        static let ecoAnimations = "ecoAnimations"
    }

    /// Default ON: Touch Bar and Control Strip item appear only while Antigravity is the focused app.
    var onlyWhenAntigravityFocused: Bool {
        get { defaults.object(forKey: Keys.onlyWhenAntigravityFocused) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.onlyWhenAntigravityFocused) }
    }

    /// Default ON: Automatically presents the full Touch Bar when Antigravity gains focus.
    var autoShowInAntigravity: Bool {
        get { defaults.object(forKey: Keys.autoShowInAntigravity) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.autoShowInAntigravity) }
    }

    var popOnStatusChange: Bool {
        get { defaults.bool(forKey: Keys.popOnStatusChange) }
        set { defaults.set(newValue, forKey: Keys.popOnStatusChange) }
    }

    var playSoundOnDone: Bool {
        get { defaults.bool(forKey: Keys.playSoundOnDone) }
        set { defaults.set(newValue, forKey: Keys.playSoundOnDone) }
    }

    var runSlashImmediately: Bool {
        get { defaults.bool(forKey: Keys.runSlashImmediately) }
        set { defaults.set(newValue, forKey: Keys.runSlashImmediately) }
    }

    /// Eco CPU mode (default ON): pauses mascot animation timer completely when Antigravity is idle or closed.
    var ecoAnimations: Bool {
        get { defaults.object(forKey: Keys.ecoAnimations) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.ecoAnimations) }
    }

    var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    var launchAtLogin: Bool {
        get { FileManager.default.fileExists(atPath: launchAgentURL.path) }
        set { setLaunchAtLogin(newValue) }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let fm = FileManager.default
        if !enabled {
            try? fm.removeItem(at: launchAgentURL)
            return
        }

        let appExec = "/Applications/AntigravityBuddy.app/Contents/MacOS/AntigravityBuddy"
        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": [appExec],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        try? fm.createDirectory(at: launchAgentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: launchAgentURL, options: .atomic)
        }
    }
}
