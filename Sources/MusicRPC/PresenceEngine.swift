import Foundation
import AppKit

final class PresenceEngine {
    struct Status {
        var enabled: Bool
        var rpcState: DiscordRPC.State
        var nowPlaying: NowPlaying?
        var artwork: ArtworkInfo?
        var lastError: String?
        var automationDenied: Bool
    }

    private struct Session {
        var trackKey: String
        var startMs: Int
        var endMs: Int
        var duration: Double
        var paused: Bool
    }

    private let prefs = Preferences.shared
    private let rpc = DiscordRPC()
    private let nowPlayingService = NowPlayingService()
    private let artworkService = ArtworkService()
    private let playbackMonitor = MusicPlaybackMonitor()

    private var timer: Timer?
    private var pollInFlight = false
    private var pollAgain = false
    private var playbackChangeWork: DispatchWorkItem?
    private var lastResult: NowPlaying?
    private var currentArtwork: ArtworkInfo?
    private var artworkKey: String?
    private var artworkSignature = ""
    private var artworkRetryAt: Date?
    private var session: Session?
    private var lastSignature: String?
    private var lastSentAt: Date = .distantPast
    private var lastSentHadLargeImage = false
    private var lastSentHadSmallImage = false
    private var presenceGeneration = 0
    private var pendingWork: DispatchWorkItem?
    private var lastConnectAttempt: Date = .distantPast
    private var automationDenied = false
    private var lastError: String?
    private var disabledCleared = false
    private var isRunning = false

    var onStatus: ((Status) -> Void)?

    func start() {
        guard !isRunning else { return }
        isRunning = true
        rpc.onStateChange = { [weak self] state in
            guard let self else { return }
            Log.write("RPC état: \(state)")
            if state == .ready {
                self.lastSignature = nil
                self.sendCurrentPresence(force: true)
            }
            self.emitStatus()
        }
        rpc.onError = { [weak self] message in
            guard let self else { return }
            self.lastError = message
            self.lastSignature = nil
            self.lastSentAt = Date().addingTimeInterval(10)
            self.emitStatus()
        }
        rpc.onActivityResponse = { object in
            guard let data = object["data"] as? [String: Any] else { return }
            let name = data["name"] as? String ?? "?"
            let assets = data["assets"] as? [String: Any]
            let image = assets?["large_image"] as? String
            let detailsURL = data["details_url"] as? String
            let stateURL = data["state_url"] as? String
            let largeURL = assets?["large_url"] as? String
            let smallURL = assets?["small_url"] as? String
            let statusDisplay = data["status_display_type"] as? Int
            let buttons = data["buttons"] as? [String] ?? []
            let metadata = data["metadata"] as? [String: Any]
            let buttonURLs = metadata?["button_urls"] as? [String] ?? []
            Log.write(
                "Présence OK: name=\(name) cover=\(image?.prefix(40) ?? "nil") " +
                "urls=\(detailsURL != nil)/\(stateURL != nil)/\(largeURL != nil)/\(smallURL != nil) " +
                "status=\(statusDisplay.map(String.init) ?? "nil") " +
                "buttons=\(buttons.count)/\(buttonURLs.count)"
            )
        }
        playbackMonitor.onChange = { [weak self] in
            self?.playbackDidChange()
        }
        playbackMonitor.start()
        startTimer()
        poll()
    }

    func stop(clear: Bool) {
        isRunning = false
        playbackMonitor.stop()
        playbackMonitor.onChange = nil
        playbackChangeWork?.cancel()
        playbackChangeWork = nil
        timer?.invalidate()
        timer = nil
        pendingWork?.cancel()
        pendingWork = nil
        artworkService.flushCache()
        if clear {
            rpc.disconnect(clear: true)
        }
        rpc.onStateChange = nil
        rpc.onError = nil
        rpc.onActivityResponse = nil
    }

    private var effectivePollInterval: TimeInterval {
        if lastResult?.state == .playing {
            return prefs.pollInterval
        }
        return max(10.0, prefs.pollInterval)
    }

    private func startTimer() {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: effectivePollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        newTimer.tolerance = 0.5
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func playbackDidChange() {
        playbackChangeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.playbackChangeWork = nil
            self.poll()
        }
        playbackChangeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func poll() {
        if prefs.enabled {
            disabledCleared = false
            connectIfNeeded()
        } else if !disabledCleared {
            disabledCleared = true
            lastSignature = nil
            rpc.disconnect(clear: true)
        }

        guard !pollInFlight else {
            pollAgain = true
            return
        }
        pollInFlight = true
        nowPlayingService.fetch { [weak self] result in
            guard let self else { return }
            self.pollInFlight = false
            self.handle(result)
            if self.pollAgain {
                self.pollAgain = false
                self.poll()
            }
        }
    }

    private func connectIfNeeded(force: Bool = false) {
        guard rpc.state == .disconnected else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastConnectAttempt) < 10 { return }
        lastConnectAttempt = now
        rpc.connect(clientID: prefs.clientID)
    }

    private func handle(_ result: NowPlaying) {
        let previous = lastResult
        lastResult = result

        switch result.state {
        case .notRunning, .stopped:
            automationDenied = false
            lastError = nil
            session = nil
            currentArtwork = nil
            artworkKey = nil
            artworkSignature = ""
            artworkRetryAt = nil
            if lastSignature != "clear" {
                sendCurrentPresence(force: true)
            }
        case .error:
            if result.error == "automationDenied" {
                automationDenied = true
                lastError = nil
            } else {
                automationDenied = false
                lastError = result.error
            }
            if lastSignature != "clear" {
                sendCurrentPresence(force: true)
            }
        case .paused:
            automationDenied = false
            lastError = nil
            if prefs.showWhenPaused {
                handleTrack(result, previous: previous)
            } else {
                session = nil
                currentArtwork = nil
                artworkKey = nil
                artworkSignature = ""
                artworkRetryAt = nil
                if lastSignature != "clear" {
                    sendCurrentPresence(force: true)
                }
            }
        case .playing:
            automationDenied = false
            lastError = nil
            handleTrack(result, previous: previous)
        }

        if previous?.state != result.state {
            startTimer()
        }
        emitStatus()
    }

    private func handleTrack(_ result: NowPlaying, previous: NowPlaying?) {
        let key = result.trackKey
        let now = Date()
        let retryDue = artworkRetryAt.map { now >= $0 } ?? false

        if artworkKey != key {
            artworkKey = key
            currentArtwork = nil
            artworkSignature = ""
            artworkRetryAt = nil
            fetchArtwork(for: result)
        } else if currentArtwork == nil && retryDue {
            artworkRetryAt = nil
            artworkSignature = ""
            fetchArtwork(for: result)
        }

        updateSession(for: result, previous: previous)

        let trackChanged = previous == nil || previous!.trackKey != key
        let stateChanged = previous == nil || previous!.state != result.state
        if trackChanged {
            // Leave the artwork lookup a moment to avoid a blank first card / missing links.
            schedulePresence(force: true, delay: 1.2)
        } else if stateChanged {
            schedulePresence(force: true, delay: 0)
        } else {
            schedulePresence(force: false, delay: 0)
        }
    }

    private func updateSession(for result: NowPlaying, previous: NowPlaying?) {
        let nowMs = Int(Date().timeIntervalSince1970 * 1000)
        let key = result.trackKey
        let positionMs = Int(max(0, result.position) * 1000)
        let durationMs = Int(max(0, result.duration) * 1000)

        if var current = session, current.trackKey == key {
            if result.state == .paused {
                current.paused = true
                current.duration = result.duration
                session = current
                return
            }

            if current.paused || previous?.state == .paused {
                current.startMs = nowMs - positionMs
                current.endMs = current.startMs + durationMs
                current.duration = result.duration
                current.paused = false
                session = current
                return
            }

            current.paused = false
            let durationChanged = abs(current.duration - result.duration) > 1
            let expectedPositionMs = nowMs - current.startMs
            let drift = abs(expectedPositionMs - positionMs)
            if drift > 3000 || durationChanged {
                current.startMs = nowMs - positionMs
                current.endMs = current.startMs + durationMs
                current.duration = result.duration
            }
            session = current
            return
        }

        session = Session(
            trackKey: key,
            startMs: nowMs - positionMs,
            endMs: nowMs - positionMs + durationMs,
            duration: result.duration,
            paused: result.state == .paused
        )
    }

    private func buildActivity() -> [String: Any]? {
        guard let result = lastResult, result.hasTrack else { return nil }
        if result.state == .paused && !prefs.showWhenPaused { return nil }

        var activity: [String: Any] = [:]
        let serviceName = "Apple Music"
        let name = format(prefs.nameString, track: result, fallback: serviceName)
        activity["name"] = name.isEmpty ? serviceName : name
        activity["type"] = prefs.activityType.rawValue
        if prefs.statusDisplay != .off {
            activity["status_display_type"] = prefs.statusDisplay.rawValue
        }

        let details = format(prefs.detailsString, track: result, fallback: "")
        if !details.isEmpty {
            activity["details"] = details
        }

        var state = format(prefs.stateString, track: result, fallback: "")
        if result.state == .paused && !state.isEmpty {
            state = L("activity.paused") + " " + state
        }
        if !state.isEmpty {
            activity["state"] = state
        }

        if let link = linkURL(prefs.detailsLink) {
            activity["details_url"] = link.absoluteString
        }
        if let link = linkURL(prefs.stateLink) {
            activity["state_url"] = link.absoluteString
        }

        var assets: [String: Any] = [:]
        if let large = imageValue(prefs.largeImageType) {
            assets["large_image"] = large
            let text = format(prefs.largeTextString, track: result, fallback: result.album)
            if !text.isEmpty { assets["large_text"] = text }
            if let link = linkURL(prefs.largeImageLink) {
                assets["large_url"] = link.absoluteString
            }
        }
        if let small = imageValue(prefs.smallImageType) {
            assets["small_image"] = small
            let text = format(prefs.smallTextString, track: result, fallback: result.artist)
            if !text.isEmpty { assets["small_text"] = text }
            if let link = linkURL(prefs.smallImageLink) {
                assets["small_url"] = link.absoluteString
            }
        }
        if !assets.isEmpty {
            activity["assets"] = assets
        }

        if result.state == .playing,
           prefs.showTimestamps,
           let session,
           session.duration > 0,
           !session.paused {
            activity["timestamps"] = [
                "start": session.startMs,
                "end": session.endMs,
            ]
        }

        if prefs.showButtons {
            let url = currentArtwork?.trackURL ?? fallbackTrackURL(for: result)
            if let url {
                activity["buttons"] = [[
                    "label": L("activity.listen"),
                    "url": url.absoluteString,
                ]]
            }
        }

        return activity
    }

    private func imageValue(_ source: ImageSource) -> String? {
        switch source {
        case .album:
            return currentArtwork?.imageURL.absoluteString
        case .artist:
            return (currentArtwork?.artistImageURL ?? currentArtwork?.imageURL)?.absoluteString
        case .disabled:
            return nil
        }
    }

    private func linkURL(_ target: LinkTarget) -> URL? {
        switch target {
        case .album:
            return currentArtwork?.albumURL ?? currentArtwork?.trackURL
        case .artist:
            return currentArtwork?.artistURL
        case .disabled:
            return nil
        }
    }

    private func format(_ template: String, track: NowPlaying, fallback: String) -> String {
        var text = template
        text = text.replacingOccurrences(of: "{name}", with: track.title)
        text = text.replacingOccurrences(of: "{title}", with: track.title)
        text = text.replacingOccurrences(of: "{artist}", with: track.artist)
        text = text.replacingOccurrences(of: "{author}", with: track.artist)
        text = text.replacingOccurrences(of: "{album}", with: track.album)
        text = text.replacingOccurrences(of: "{service}", with: "Apple Music")
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return truncate(trimmed.isEmpty ? fallback : trimmed, 128)
    }

    private func fallbackTrackURL(for result: NowPlaying) -> URL? {
        let term = [result.title, result.artist]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !term.isEmpty else { return nil }
        var components = URLComponents(string: "https://music.apple.com/\(AppLocale.countryCode.lowercased())/search")!
        components.queryItems = [URLQueryItem(name: "term", value: term)]
        return components.url
    }

    private func truncate(_ value: String, _ limit: Int) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(max(0, limit - 1))) + "…"
    }

    private func fetchArtwork(for track: NowPlaying) {
        let key = track.trackKey
        artworkService.lookup(for: track, needsArtistImage: prefs.needsArtistArtwork) { [weak self] info in
            guard let self, self.artworkKey == key else { return }

            let signature = "\(info?.imageURL.absoluteString ?? "")|\(info?.artistImageURL?.absoluteString ?? "")"
            let changed = signature != self.artworkSignature
            self.currentArtwork = info
            self.artworkSignature = signature

            if info != nil {
                self.artworkRetryAt = nil
            } else {
                self.artworkRetryAt = Date().addingTimeInterval(30)
            }

            Log.write(
                "Artwork: albumURL=\(info?.albumURL != nil) " +
                "artistURL=\(info?.artistURL != nil) " +
                "artistImage=\(info?.artistImageURL != nil)"
            )
            self.emitStatus()
            if info != nil && changed {
                self.schedulePresence(force: true, delay: 0)
            }
        }
    }

    private func refreshArtworkIfNeeded() {
        guard prefs.needsArtistArtwork,
              currentArtwork?.artistImageURL == nil,
              let track = lastResult,
              track.hasTrack else { return }
        artworkKey = track.trackKey
        fetchArtwork(for: track)
    }

    private func schedulePresence(force: Bool, delay: TimeInterval) {
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingWork = nil
            self.sendCurrentPresence(force: force)
        }
        pendingWork = work
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            work.perform()
        }
    }

    private func sendCurrentPresence(force: Bool) {
        guard prefs.enabled, rpc.state == .ready else { return }
        // Music can report playing/paused before track metadata is readable.
        if let result = lastResult, (result.state == .playing || result.state == .paused), !result.hasTrack {
            return
        }

        let activity = buildActivity()
        let signature: String
        if let activity,
           let data = try? JSONSerialization.data(withJSONObject: activity, options: [.sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            signature = text
        } else {
            signature = "clear"
        }

        if !force && signature == lastSignature { return }

        let wait = 4.0 - Date().timeIntervalSince(lastSentAt)
        if wait > 0 {
            pendingWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingWork = nil
                self.sendCurrentPresence(force: true)
            }
            pendingWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
            return
        }

        lastSentAt = Date()
        lastSignature = signature
        presenceGeneration += 1
        let generation = presenceGeneration

        let newAssets = activity?["assets"] as? [String: Any]
        let newLarge = newAssets?["large_image"] != nil
        let newSmall = newAssets?["small_image"] != nil
        let mustClear = (lastSentHadLargeImage && !newLarge) || (lastSentHadSmallImage && !newSmall)

        if let activity {
            if mustClear {
                rpc.setActivity(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.presenceGeneration == generation else { return }
                    self.rpc.setActivity(activity)
                    self.lastSentHadLargeImage = newLarge
                    self.lastSentHadSmallImage = newSmall
                }
                Log.write("SET_ACTIVITY: \(activity["details"] as? String ?? "?") (assets cleared)")
            } else {
                rpc.setActivity(activity)
                lastSentHadLargeImage = newLarge
                lastSentHadSmallImage = newSmall
                Log.write("SET_ACTIVITY: \(activity["details"] as? String ?? "?")")
            }
        } else {
            rpc.setActivity(nil)
            lastSentHadLargeImage = false
            lastSentHadSmallImage = false
            Log.write("SET_ACTIVITY: clear")
        }
    }

    func clearArtworkCache() {
        artworkService.clearCache()
        currentArtwork = nil
        artworkKey = nil
        artworkSignature = ""
        artworkRetryAt = nil
        if let track = lastResult, track.hasTrack {
            artworkKey = track.trackKey
            fetchArtwork(for: track)
        }
        lastSignature = nil
        schedulePresence(force: true, delay: 0)
        emitStatus()
    }

    func preferencesDidChange() {
        lastSignature = nil
        startTimer()
        if prefs.enabled {
            connectIfNeeded(force: true)
            poll()
            refreshArtworkIfNeeded()
            schedulePresence(force: true, delay: 0)
        } else {
            pendingWork?.cancel()
            pendingWork = nil
            rpc.disconnect(clear: true)
            poll()
        }
        emitStatus()
    }

    func clientIDDidChange() {
        rpc.disconnect(clear: true)
        lastConnectAttempt = .distantPast
        lastSignature = nil
        if prefs.enabled {
            connectIfNeeded(force: true)
        }
        emitStatus()
    }

    func refresh() {
        lastSignature = nil
        lastConnectAttempt = .distantPast
        startTimer()
        poll()
        if prefs.enabled {
            schedulePresence(force: true, delay: 0)
        }
        emitStatus()
    }

    func systemDidWake() {
        rpc.disconnect(clear: false)
        lastConnectAttempt = .distantPast
        lastSignature = nil
        startTimer()
        poll()
        emitStatus()
    }

    func requestMusicAccess() {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
        if apps.isEmpty {
            let url = URL(fileURLWithPath: "/System/Applications/Music.app")
            NSWorkspace.shared.openApplication(
                at: url,
                configuration: NSWorkspace.OpenConfiguration()
            ) { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.poll()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.poll() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.poll() }
                }
            }
        } else {
            poll()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.poll()
            }
        }
    }

    private func emitStatus() {
        let status = Status(
            enabled: prefs.enabled,
            rpcState: rpc.state,
            nowPlaying: lastResult,
            artwork: currentArtwork,
            lastError: lastError,
            automationDenied: automationDenied
        )
        DispatchQueue.main.async { [weak self] in
            self?.onStatus?(status)
        }
    }
}