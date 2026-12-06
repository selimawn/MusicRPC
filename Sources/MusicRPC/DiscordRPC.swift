import Foundation
import Darwin

final class DiscordRPC {
    enum State: Equatable {
        case disconnected
        case connecting
        case ready
    }

    private let lock = NSLock()
    private let stateLock = NSLock()
    private let flagLock = NSLock()

    private var fd: Int32 = -1
    private var generation: UInt64 = 0
    private var intentionalDisconnect = false
    private var _state: State = .disconnected
    private let pid: Int32 = getpid()

    var onStateChange: ((State) -> Void)?
    var onError: ((String) -> Void)?
    var onActivityResponse: (([String: Any]) -> Void)?

    var state: State {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _state
    }

    private func setState(_ newState: State) {
        stateLock.lock()
        let changed = _state != newState
        _state = newState
        stateLock.unlock()
        if changed {
            DispatchQueue.main.async { [weak self] in
                self?.onStateChange?(newState)
            }
        }
    }

    func connect(clientID: String) {
        let trimmed = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 15,
              trimmed.count <= 22,
              trimmed.allSatisfy({ $0.isNumber }) else {
            Log.write("ID Discord invalide")
            setState(.disconnected)
            return
        }
        if state == .ready || state == .connecting { return }

        flagLock.lock()
        intentionalDisconnect = false
        flagLock.unlock()

        for path in Self.socketPaths() {
            if tryConnect(path: path, clientID: trimmed) {
                return
            }
        }
        setState(.disconnected)
    }

    private func tryConnect(path: String, clientID: String) -> Bool {
        let socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socketFD >= 0 else { return false }

        var noSigPipe: Int32 = 1
        setsockopt(
            socketFD,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &noSigPipe,
            socklen_t(MemoryLayout<Int32>.size)
        )

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            close(socketFD)
            return false
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
        }

        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.connect(socketFD, sockaddrPointer, length)
            }
        }
        guard result == 0 else {
            close(socketFD)
            return false
        }

        lock.lock()
        fd = socketFD
        generation &+= 1
        let myGeneration = generation
        lock.unlock()

        setState(.connecting)
        let handshake: [String: Any] = ["v": 1, "client_id": clientID]
        guard send(opcode: 0, object: handshake) else {
            closeSocket()
            setState(.disconnected)
            return false
        }
        startReadThread(socketFD: socketFD, generation: myGeneration)

        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.state == .connecting else { return }
            self.lock.lock()
            let isCurrentConnection = self.generation == myGeneration
            self.lock.unlock()
            guard isCurrentConnection else { return }
            Log.write("Timeout handshake Discord")
            self.disconnect(clear: false)
        }
        return true
    }

    private static func socketPaths() -> [String] {
        var directories: [String] = []
        let temp = NSTemporaryDirectory()
        if !temp.isEmpty { directories.append(temp) }
        if let env = ProcessInfo.processInfo.environment["TMPDIR"],
           !env.isEmpty,
           !directories.contains(env) {
            directories.append(env)
        }
        directories.append("/tmp")
        directories.append(
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/discord", isDirectory: true)
                .path
        )

        var paths: [String] = []
        for directory in directories {
            for index in 0..<10 {
                let path = (directory as NSString).appendingPathComponent("discord-ipc-\(index)")
                if access(path, F_OK) == 0 {
                    paths.append(path)
                }
            }
        }
        return paths
    }

    private func startReadThread(socketFD: Int32, generation: UInt64) {
        let thread = Thread { [weak self] in
            self?.readLoop(socketFD: socketFD, generation: generation)
        }
        thread.name = "DiscordRPC.read"
        thread.qualityOfService = .utility
        thread.start()
    }

    private func readLoop(socketFD: Int32, generation: UInt64) {
        var buffer = Data()
        while true {
            var chunk = [UInt8](repeating: 0, count: 4096)
            let count = recv(socketFD, &chunk, chunk.count, 0)
            if count > 0 {
                buffer.append(contentsOf: chunk[0..<count])
                while let frame = Self.nextFrame(from: &buffer) {
                    handle(opcode: frame.0, payload: frame.1)
                }
            } else if count < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }

        flagLock.lock()
        let wasIntentional = intentionalDisconnect
        flagLock.unlock()

        var shouldNotify = false
        lock.lock()
        if generation == self.generation {
            self.generation &+= 1
            let socketToClose = fd
            fd = -1
            lock.unlock()
            if socketToClose >= 0 {
                shutdown(socketToClose, SHUT_RDWR)
                close(socketToClose)
            }
            shouldNotify = !wasIntentional
        } else {
            lock.unlock()
        }

        if shouldNotify {
            Log.write("Discord déconnecté")
            setState(.disconnected)
        }
    }

    private static func nextFrame(from buffer: inout Data) -> (UInt32, Data)? {
        guard buffer.count >= 8 else { return nil }
        let header = [UInt8](buffer.prefix(8))
        let opcode = UInt32(header[0])
            | (UInt32(header[1]) << 8)
            | (UInt32(header[2]) << 16)
            | (UInt32(header[3]) << 24)
        let length = UInt32(header[4])
            | (UInt32(header[5]) << 8)
            | (UInt32(header[6]) << 16)
            | (UInt32(header[7]) << 24)
        guard length <= 1_000_000 else {
            buffer.removeAll()
            return nil
        }
        let total = 8 + Int(length)
        guard buffer.count >= total else { return nil }
        let payload = buffer.subdata(in: 8..<total)
        buffer.removeSubrange(0..<total)
        return (opcode, payload)
    }

    private func handle(opcode: UInt32, payload: Data) {
        if opcode == 2 {
            disconnect(clear: false)
            return
        }
        guard opcode == 1,
              let json = try? JSONSerialization.jsonObject(with: payload),
              let object = json as? [String: Any] else {
            return
        }

        if let event = object["evt"] as? String {
            if event == "READY" {
                Log.write("Discord READY")
                setState(.ready)
            } else if event == "ERROR" {
                let data = object["data"] as? [String: Any]
                let message = data?["message"] as? String ?? "erreur inconnue"
                let code = data?["code"] as? Int ?? 0
                Log.write("Discord ERROR \(code): \(message)")
                DispatchQueue.main.async { [weak self] in
                    self?.onError?("Discord: \(message)")
                }
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.onActivityResponse?(object)
            }
        }
    }

    private func send(opcode: UInt32, object: Any) -> Bool {
        guard let payload = try? JSONSerialization.data(withJSONObject: object),
              payload.count < 1_000_000 else {
            return false
        }

        var data = Data()
        var littleOpcode = opcode.littleEndian
        var littleLength = UInt32(payload.count).littleEndian
        withUnsafeBytes(of: &littleOpcode) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: &littleLength) { data.append(contentsOf: $0) }
        data.append(payload)

        lock.lock()
        defer { lock.unlock() }
        guard fd >= 0 else { return false }

        var offset = 0
        return data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            while offset < data.count {
                let written = Darwin.send(fd, base.advanced(by: offset), data.count - offset, 0)
                if written > 0 {
                    offset += written
                } else if written < 0 && errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
    }

    func setActivity(_ activity: [String: Any]?) {
        guard state == .ready else { return }
        var args: [String: Any] = ["pid": Int(pid)]
        if let activity {
            args["activity"] = activity
        } else {
            args["activity"] = NSNull()
        }
        let command: [String: Any] = [
            "cmd": "SET_ACTIVITY",
            "args": args,
            "nonce": UUID().uuidString,
        ]
        if !send(opcode: 1, object: command) {
            Log.write("Échec d'envoi SET_ACTIVITY")
            disconnect(clear: false)
        }
    }

    func disconnect(clear: Bool) {
        flagLock.lock()
        intentionalDisconnect = true
        flagLock.unlock()

        if clear && state == .ready {
            var args: [String: Any] = ["pid": Int(pid)]
            args["activity"] = NSNull()
            let command: [String: Any] = [
                "cmd": "SET_ACTIVITY",
                "args": args,
                "nonce": UUID().uuidString,
            ]
            _ = send(opcode: 1, object: command)
        }

        closeSocket()
        setState(.disconnected)
    }

    private func closeSocket() {
        lock.lock()
        generation &+= 1
        let socketToClose = fd
        fd = -1
        lock.unlock()
        if socketToClose >= 0 {
            shutdown(socketToClose, SHUT_RDWR)
            close(socketToClose)
        }
    }
}