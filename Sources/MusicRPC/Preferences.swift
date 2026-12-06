import Foundation

enum ActivityKind: Int, CaseIterable {
    case listening = 2
    case playing = 0

    var title: String {
        switch self {
        case .listening: return L("settings.activity.listening")
        case .playing: return L("settings.activity.playing")
        }
    }
}

enum StatusDisplay: Int, CaseIterable {
    case off = 0
    case artist = 1
    case track = 2

    var title: String {
        switch self {
        case .off: return L("settings.status.off")
        case .artist: return L("settings.status.artist")
        case .track: return L("settings.status.track")
        }
    }
}

enum ImageSource: Int, CaseIterable {
    case album = 0
    case artist = 1
    case disabled = 2

    var title: String {
        switch self {
        case .album: return L("settings.image.album")
        case .artist: return L("settings.image.artist")
        case .disabled: return L("settings.image.disabled")
        }
    }
}

enum LinkTarget: Int, CaseIterable {
    case album = 0
    case artist = 1
    case disabled = 2

    var title: String {
        switch self {
        case .album: return L("settings.link.album")
        case .artist: return L("settings.link.artist")
        case .disabled: return L("settings.link.disabled")
        }
    }
}

final class Preferences {
    static let shared = Preferences()
    static let defaultClientID = "1579233188771930112"

    private let defaults = UserDefaults.standard

    private enum Key {
        static let clientID = "clientID"
        static let enabled = "enabled"
        static let activityType = "activityType"
        static let statusDisplay = "statusDisplay"
        static let nameString = "nameString"
        static let detailsString = "detailsString"
        static let stateString = "stateString"
        static let largeTextString = "largeTextString"
        static let smallTextString = "smallTextString"
        static let largeImageType = "largeImageType"
        static let smallImageType = "smallImageType"
        static let largeImageLink = "largeImageLink"
        static let smallImageLink = "smallImageLink"
        static let detailsLink = "detailsLink"
        static let stateLink = "stateLink"
        static let showTimestamps = "showTimestamps"
        static let showButtons = "showButtons"
        static let showWhenPaused = "showWhenPaused"
        static let showTrackInMenuBar = "showTrackInMenuBar"
        static let pollInterval = "pollInterval"
        static let launchAtLogin = "launchAtLogin"
    }

    private static let defaultValues: [String: Any] = [
        Key.clientID: defaultClientID,
        Key.enabled: true,
        Key.activityType: ActivityKind.listening.rawValue,
        Key.statusDisplay: StatusDisplay.off.rawValue,
        Key.nameString: "Apple Music",
        Key.detailsString: "{name}",
        Key.stateString: "{artist} · {album}",
        Key.largeTextString: "{album}",
        Key.smallTextString: "{artist}",
        Key.largeImageType: ImageSource.album.rawValue,
        Key.smallImageType: ImageSource.artist.rawValue,
        Key.largeImageLink: LinkTarget.album.rawValue,
        Key.smallImageLink: LinkTarget.artist.rawValue,
        Key.detailsLink: LinkTarget.album.rawValue,
        Key.stateLink: LinkTarget.artist.rawValue,
        Key.showTimestamps: true,
        Key.showButtons: true,
        Key.showWhenPaused: true,
        Key.showTrackInMenuBar: false,
        Key.pollInterval: 5.0,
        Key.launchAtLogin: false,
    ]

    private init() {
        defaults.register(defaults: Self.defaultValues)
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

    var activityType: ActivityKind {
        get { ActivityKind(rawValue: defaults.integer(forKey: Key.activityType)) ?? .listening }
        set { defaults.set(newValue.rawValue, forKey: Key.activityType) }
    }

    var statusDisplay: StatusDisplay {
        get { StatusDisplay(rawValue: defaults.integer(forKey: Key.statusDisplay)) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: Key.statusDisplay) }
    }

    var nameString: String {
        get { defaults.string(forKey: Key.nameString) ?? "Apple Music" }
        set { defaults.set(newValue, forKey: Key.nameString) }
    }

    var detailsString: String {
        get { defaults.string(forKey: Key.detailsString) ?? "{name}" }
        set { defaults.set(newValue, forKey: Key.detailsString) }
    }

    var stateString: String {
        get { defaults.string(forKey: Key.stateString) ?? "{artist} · {album}" }
        set { defaults.set(newValue, forKey: Key.stateString) }
    }

    var largeTextString: String {
        get { defaults.string(forKey: Key.largeTextString) ?? "{album}" }
        set { defaults.set(newValue, forKey: Key.largeTextString) }
    }

    var smallTextString: String {
        get { defaults.string(forKey: Key.smallTextString) ?? "{artist}" }
        set { defaults.set(newValue, forKey: Key.smallTextString) }
    }

    var largeImageType: ImageSource {
        get {
            let raw = defaults.integer(forKey: Key.largeImageType)
            if raw == 3 { return .disabled } // ancienne valeur "disabled"
            return ImageSource(rawValue: raw) ?? .album
        }
        set { defaults.set(newValue.rawValue, forKey: Key.largeImageType) }
    }

    var smallImageType: ImageSource {
        get {
            let raw = defaults.integer(forKey: Key.smallImageType)
            if raw == 3 { return .disabled } // ancienne valeur "disabled"
            return ImageSource(rawValue: raw) ?? .artist
        }
        set { defaults.set(newValue.rawValue, forKey: Key.smallImageType) }
    }

    var largeImageLink: LinkTarget {
        get { LinkTarget(rawValue: defaults.integer(forKey: Key.largeImageLink)) ?? .album }
        set { defaults.set(newValue.rawValue, forKey: Key.largeImageLink) }
    }

    var smallImageLink: LinkTarget {
        get { LinkTarget(rawValue: defaults.integer(forKey: Key.smallImageLink)) ?? .artist }
        set { defaults.set(newValue.rawValue, forKey: Key.smallImageLink) }
    }

    var detailsLink: LinkTarget {
        get { LinkTarget(rawValue: defaults.integer(forKey: Key.detailsLink)) ?? .album }
        set { defaults.set(newValue.rawValue, forKey: Key.detailsLink) }
    }

    var stateLink: LinkTarget {
        get { LinkTarget(rawValue: defaults.integer(forKey: Key.stateLink)) ?? .artist }
        set { defaults.set(newValue.rawValue, forKey: Key.stateLink) }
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

    var showTrackInMenuBar: Bool {
        get { defaults.bool(forKey: Key.showTrackInMenuBar) }
        set { defaults.set(newValue, forKey: Key.showTrackInMenuBar) }
    }

    var pollInterval: TimeInterval {
        get { max(2.0, defaults.double(forKey: Key.pollInterval)) }
        set { defaults.set(newValue, forKey: Key.pollInterval) }
    }

    var launchAtLogin: Bool {
        get { defaults.bool(forKey: Key.launchAtLogin) }
        set { defaults.set(newValue, forKey: Key.launchAtLogin) }
    }

    var needsArtistArtwork: Bool {
        largeImageType == .artist || smallImageType == .artist
    }

    func reset() {
        for (key, value) in Self.defaultValues {
            if key == Key.clientID || key == Key.launchAtLogin { continue }
            defaults.set(value, forKey: key)
        }
    }
}