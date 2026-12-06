import Foundation
import Darwin

enum LaunchAtLogin {
    private static let label = "me.selimawn.musicrpc.loginitem"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) -> Bool {
        if enabled {
            let appPath = Bundle.main.bundlePath
            guard appPath.hasSuffix(".app") else { return false }
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", "-g", appPath],
                "RunAtLoad": true,
                "LimitLoadToSessionType": "Aqua",
                "ProcessType": "Interactive",
            ]
            do {
                try FileManager.default.createDirectory(
                    at: plistURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let data = try PropertyListSerialization.data(
                    fromPropertyList: plist,
                    format: .xml,
                    options: 0
                )
                try data.write(to: plistURL, options: .atomic)
            } catch {
                Log.write("LaunchAgent write failed: \(error)")
                return false
            }
            _ = runLaunchctl(["bootout", "gui/\(getuid())", plistURL.path])
            let ok = runLaunchctl(["bootstrap", "gui/\(getuid())", plistURL.path])
            if !ok {
                _ = runLaunchctl(["load", "-w", plistURL.path])
            }
            return ok || isEnabled
        } else {
            _ = runLaunchctl(["bootout", "gui/\(getuid())", plistURL.path])
            try? FileManager.default.removeItem(at: plistURL)
            return true
        }
    }

    @discardableResult
    private static func runLaunchctl(_ args: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return false
        }
        if process.terminationStatus != 0 {
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            Log.write("launchctl \(args.joined(separator: " ")) failed (\(process.terminationStatus)): \(output)")
            return false
        }
        return true
    }
}