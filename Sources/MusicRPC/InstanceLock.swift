import Foundation
import Darwin

enum InstanceLock {
    private static var fd: Int32 = -1

    static func acquire() -> Bool {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MusicRPC", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("musicrpc.lock").path

        fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else {
            Log.write("InstanceLock: open failed (errno \(errno)); refusing to start")
            return false
        }

        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            Log.write("InstanceLock: already held")
            close(fd)
            fd = -1
            return false
        }
        return true
    }
}