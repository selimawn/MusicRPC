import Foundation

final class Preferences {
    static let shared = Preferences()
    static let defaultClientID = "1579233188771930112"

    private let defaults = UserDefaults.standard

    private enum Key {
        static let clientID = "clientID"
        static let enabled = "enabled"
        static let showArtwork = "showArtwork"
        static let showTimestamps = "showTimestamps"
        static let showButtons = "showButtons"
        static let showWhenPaused = "showWhenPaused"
        static let pollInterval = "pollInterval"
        static let launchAtLogin = "launchAtLogin"
    }

    private init() {
        defaults.register(defaults: [
            Key.clientID: Self.defaultClientID,
            Key.enabled: true,
            Key.showArtwork: true,
            Key.showTimestamps: true,
            Key.showButtons: true,
            Key.showWhenPaused: true,
            Key.pollInterval: 5.0,
            Key.launchAtLogin: false,
        ])
    }

    var clientID: String {
        get {
            let value = defaults.string(forKey: Key.clientID) ?? Self.defaultClientID
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? Self.defaultClientID : trimmed
        }
        set { defaults.set(newValue, forKey: Key.clientID) }
    }

    var enabled: Bool {
        get { defaults.bool(forKey: Key.enabled) }
        set { defaults.set(newValue, forKey: Key.enabled) }
    }

    var showArtwork: Bool {
        get { defaults.bool(forKey: Key.showArtwork) }
        set { defaults.set(newValue, forKey: Key.showArtwork) }
    }

    var showTimestamps: Bool {
        get { defaults.bool(forKey: Key.showTimestamps) }
        set { defaults.set(newValue, forKey: Key.showTimestamps) }
    }

    var showButtons: Bool {
        get { defaults.bool(forKey: Key.showButtons) }
        set { defaults.set(newValue, forKey: Key.showButtons) }
    }

    var showWhenPaused: Bool {
        get { defaults.bool(forKey: Key.showWhenPaused) }
        set { defaults.set(newValue, forKey: Key.showWhenPaused) }
    }

    var pollInterval: TimeInterval {
        get { max(2.0, defaults.double(forKey: Key.pollInterval)) }
        set { defaults.set(newValue, forKey: Key.pollInterval) }
    }

    var launchAtLogin: Bool {
        get { defaults.bool(forKey: Key.launchAtLogin) }
        set { defaults.set(newValue, forKey: Key.launchAtLogin) }
    }
}