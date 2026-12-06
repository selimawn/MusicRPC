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

    private var timer: Timer?
    private var pollInFlight = false
    private var lastResult: NowPlaying?
    private var currentArtwork: ArtworkInfo?
    private var artworkKey: String?
    private var session: Session?
    private var lastSignature: String?
    private var lastSentAt: Date = .distantPast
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
            guard let data = object["data"] as? [String: Any],
                  let assets = data["assets"] as? [String: Any],
                  let image = assets["large_image"] as? String,
                  image.hasPrefix("mp:") else { return }
            Log.write("Présence OK (cover \(image.prefix(70))…)")
        }
        startTimer()
        poll()
    }

    func stop(clear: Bool) {
        isRunning = false
        timer?.invalidate()
        timer = nil
        pendingWork?.cancel()
        pendingWork = nil
        if clear {
            rpc.disconnect(clear: true)
        }
        rpc.onStateChange = nil
        rpc.onError = nil
        rpc.onActivityResponse = nil
    }

    private func startTimer() {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: prefs.pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        newTimer.tolerance = 0.5
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func poll() {
        guard prefs.enabled else {
            if !disabledCleared {
                disabledCleared = true
                lastSignature = nil
                rpc.disconnect(clear: true)
            }
            emitStatus()
            return
        }
        disabledCleared = false

        connectIfNeeded()
        guard !pollInFlight else { return }
        pollInFlight = true
        nowPlayingService.fetch { [weak self] result in
            guard let self else { return }
            self.pollInFlight = false
            self.handle(result)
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
                if lastSignature != "clear" {
                    sendCurrentPresence(force: true)
                }
            }
        case .playing:
            automationDenied = false
            lastError = nil
            handleTrack(result, previous: previous)
        }

        emitStatus()
    }

    private func handleTrack(_ result: NowPlaying, previous: NowPlaying?) {
        let key = result.trackKey
        if artworkKey != key {
            artworkKey = key
            currentArtwork = nil
            fetchArtwork(for: result)
        }

        updateSession(for: result, previous: previous)

        let trackChanged = previous == nil || previous!.trackKey != key
        let stateChanged = previous == nil || previous!.state != result.state
        if trackChanged {
            schedulePresence(force: true, delay: 0.35)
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
        activity["details"] = truncate(result.title.isEmpty ? "Musique" : result.title, 128)

        var stateParts: [String] = []
        if result.state == .paused {
            stateParts.append("⏸ En pause")
        }
        if !result.artist.isEmpty {
            stateParts.append(result.artist)
        }
        if !result.album.isEmpty {
            stateParts.append(result.album)
        }
        activity["state"] = truncate(stateParts.isEmpty ? "Apple Music" : stateParts.joined(separator: " · "), 128)
        activity["type"] = 2

        if prefs.showArtwork, let artwork = currentArtwork {
            let largeText = artwork.album.isEmpty ? result.album : artwork.album
            activity["assets"] = [
                "large_image": artwork.imageURL.absoluteString,
                "large_text": truncate(largeText.isEmpty ? "Apple Music" : largeText, 128),
                "small_image": "music",
                "small_text": "Apple Music",
            ]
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
                    "label": "Écouter sur Apple Music",
                    "url": url.absoluteString,
                ]]
            }
        }

        return activity
    }

    private func fallbackTrackURL(for result: NowPlaying) -> URL? {
        let term = [result.title, result.artist]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !term.isEmpty else { return nil }
        var components = URLComponents(string: "https://music.apple.com/fr/search")!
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
        artworkService.lookup(for: track) { [weak self] info in
            guard let self, self.artworkKey == key else { return }
            self.currentArtwork = info
            self.emitStatus()
            if info != nil {
                self.schedulePresence(force: true, delay: 0)
            }
        }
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

        let wait = 2.0 - Date().timeIntervalSince(lastSentAt)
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
        if let activity {
            rpc.setActivity(activity)
            Log.write("SET_ACTIVITY: \(activity["details"] as? String ?? "?")")
        } else {
            rpc.setActivity(nil)
            Log.write("SET_ACTIVITY: clear")
        }
    }

    func preferencesDidChange() {
        lastSignature = nil
        if prefs.enabled {
            startTimer()
            connectIfNeeded(force: true)
            poll()
            schedulePresence(force: true, delay: 0)
        } else {
            timer?.invalidate()
            timer = nil
            pendingWork?.cancel()
            pendingWork = nil
            rpc.disconnect(clear: true)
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
        if prefs.enabled {
            startTimer()
            poll()
            schedulePresence(force: true, delay: 0)
        }
        emitStatus()
    }

    func systemDidWake() {
        rpc.disconnect(clear: false)
        lastConnectAttempt = .distantPast
        lastSignature = nil
        if prefs.enabled {
            startTimer()
            poll()
        }
        emitStatus()
    }

    func requestMusicAccess() {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
        if apps.isEmpty {
            let url = URL(fileURLWithPath: "/System/Applications/Music.app")
            NSWorkspace.shared.openApplication(
                at: url,
                configuration: NSWorkspace.OpenConfiguration()
            ) { _, _ in }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.poll()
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