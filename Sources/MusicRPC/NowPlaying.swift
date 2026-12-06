import Foundation
import AppKit
import Darwin

struct NowPlaying {
    enum State: String {
        case playing
        case paused
        case stopped
        case notRunning
        case error
    }

    var state: State
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var duration: Double = 0
    var position: Double = 0
    var databaseID: String = ""
    var persistentID: String = ""
    var error: String?

    init(
        state: State,
        title: String = "",
        artist: String = "",
        album: String = "",
        duration: Double = 0,
        position: Double = 0,
        databaseID: String = "",
        persistentID: String = "",
        error: String? = nil
    ) {
        self.state = state
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
        self.databaseID = databaseID
        self.persistentID = persistentID
        self.error = error
    }

    var isPlaying: Bool { state == .playing }
    var hasTrack: Bool { state == .playing || state == .paused }

    var trackKey: String {
        if !persistentID.isEmpty { return "pid:\(persistentID)" }
        if !databaseID.isEmpty && databaseID != "0" { return "db:\(databaseID)" }
        return "meta:\(title)|\(artist)|\(album)".lowercased()
    }
}

final class NowPlayingService {
    private let queue = DispatchQueue(label: "me.selimawn.musicrpc.nowplaying", qos: .utility)

    private let script = #"""
    (() => {
      const Music = Application("com.apple.Music");
      if (!Music.running()) return JSON.stringify({ state: "notrunning" });

      const looksDenied = (e) => {
        const m = String(e).toLowerCase();
        return m.indexOf("-1743") >= 0
            || m.indexOf("not authorized") >= 0
            || m.indexOf("autoris") >= 0
            || m.indexOf("apple events") >= 0;
      };

      let rawState;
      try {
        rawState = Music.playerState();
      } catch (e) {
        return JSON.stringify({ state: looksDenied(e) ? "automationDenied" : "error", error: String(e) });
      }

      let state = String(rawState).toLowerCase();
      if (state.indexOf("playing") >= 0) state = "playing";
      else if (state.indexOf("paused") >= 0) state = "paused";
      else if (state.indexOf("stopped") >= 0) state = "stopped";
      else if (state.indexOf("fast") >= 0 || state.indexOf("rewind") >= 0) state = "playing";
      else state = "stopped";

      if (state === "stopped") return JSON.stringify({ state: "stopped" });

      let track = null;
      try {
        track = Music.currentTrack();
      } catch (e) {
        return JSON.stringify({ state: "stopped" });
      }
      if (!track) return JSON.stringify({ state: "stopped" });

      const val = (fn) => {
        try {
          const v = fn();
          return (v === undefined || v === null) ? null : v;
        } catch (e) {
          return null;
        }
      };

      return JSON.stringify({
        state: state,
        title: String(val(() => track.name()) || ""),
        artist: String(val(() => track.artist()) || ""),
        album: String(val(() => track.album()) || ""),
        duration: Number(val(() => track.duration()) || 0),
        position: Number(val(() => Music.playerPosition()) || 0),
        databaseID: String(val(() => track.databaseID()) || ""),
        persistentID: String(val(() => track.persistentID()) || "")
      });
    })()
    """#

    func fetch(completion: @escaping (NowPlaying) -> Void) {
        let musicRunning = !NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.Music")
            .isEmpty
        guard musicRunning else {
            completion(NowPlaying(state: .notRunning))
            return
        }

        queue.async { [weak self] in
            guard let self else { return }
            let result = self.runScript()
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    private func runScript() -> NowPlaying {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script]

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        do {
            try process.run()
        } catch {
            return NowPlaying(state: .error, error: "osascript: \(error.localizedDescription)")
        }

        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 12) {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 14) {
            if process.isRunning { kill(pid, SIGKILL) }
        }

        process.waitUntilExit()

        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let stdout = String(data: outputData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stderr = String(data: errorData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if process.terminationStatus != 0 {
            let lower = stderr.lowercased()
            if lower.contains("-1743") || lower.contains("not authorized") || lower.contains("autoris") {
                return NowPlaying(state: .error, error: "automationDenied")
            }
            return NowPlaying(
                state: .error,
                error: stderr.isEmpty ? "osascript exit \(process.terminationStatus)" : stderr
            )
        }

        guard let data = stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any],
              let stateRaw = object["state"] as? String else {
            return NowPlaying(state: .error, error: "réponse AppleScript invalide")
        }

        if stateRaw == "automationDenied" {
            return NowPlaying(state: .error, error: "automationDenied")
        }
        if stateRaw == "error" {
            return NowPlaying(
                state: .error,
                error: object["error"] as? String ?? "erreur AppleScript"
            )
        }

        var result = NowPlaying(state: .stopped)
        switch stateRaw {
        case "notrunning": result.state = .notRunning
        case "stopped": result.state = .stopped
        case "paused": result.state = .paused
        case "playing": result.state = .playing
        default: result.state = .stopped
        }

        result.title = object["title"] as? String ?? ""
        result.artist = object["artist"] as? String ?? ""
        result.album = object["album"] as? String ?? ""
        result.duration = (object["duration"] as? NSNumber)?.doubleValue ?? 0
        result.position = (object["position"] as? NSNumber)?.doubleValue ?? 0
        result.databaseID = object["databaseID"] as? String ?? ""
        result.persistentID = object["persistentID"] as? String ?? ""
        return result
    }
}