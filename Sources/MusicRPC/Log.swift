import Foundation

enum Log {
    static let path: String = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("MusicRPC.log").path
    }()

    private static let queue = DispatchQueue(label: "me.selimawn.musicrpc.log")
    private static let formatter = ISO8601DateFormatter()

    static func write(_ message: String) {
        queue.async {
            let url = URL(fileURLWithPath: path)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
               let size = attrs[.size] as? NSNumber,
               size.intValue > 512 * 1024 {
                rotate(at: url)
            }

            let line = "[\(formatter.string(from: Date()))] \(message)\n"
            if !FileManager.default.fileExists(atPath: path) {
                FileManager.default.createFile(atPath: path, contents: nil)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(line.utf8))
            }
            #if DEBUG
            print(message)
            #endif
        }
    }

    private static func rotate(at url: URL) {
        let backup1 = URL(fileURLWithPath: path + ".1")
        let backup2 = URL(fileURLWithPath: path + ".2")
        try? FileManager.default.removeItem(at: backup2)
        if FileManager.default.fileExists(atPath: backup1.path) {
            try? FileManager.default.moveItem(at: backup1, to: backup2)
        }
        try? FileManager.default.moveItem(at: url, to: backup1)
    }
}