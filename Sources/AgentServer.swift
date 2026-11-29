import Foundation

final class AgentServer: @unchecked Sendable {
    static let shared = AgentServer()
    static let launchArgument = "--agent-launch"

    static var launchedByAgent: Bool { CommandLine.arguments.contains(launchArgument) }

    private let queue = DispatchQueue(label: "com.andersonbr.scrunny.agent", qos: .utility)
    private var source: DispatchSourceRead?
    private var listener: Int32 = -1

    func start() {
        queue.async { self.listen() }
    }

    func stop() {
        queue.sync {
            source?.cancel()
            source = nil
            if listener >= 0 {
                unlink(AgentSocket.path)
            }
        }
    }

    private func listen() {
        guard source == nil else { return }
        let path = AgentSocket.path
        let directory = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        guard var address = AgentSocket.address(path) else {
            NSLog("Scrunny: agent socket path too long")
            return
        }
        if let existing = AgentSocket.connect(path) {
            close(existing)
            NSLog("Scrunny: agent socket already served")
            return
        }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let previous = umask(0o177)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        umask(previous)
        guard bound == 0, chmod(path, 0o600) == 0, Darwin.listen(fd, 16) == 0 else {
            NSLog("Scrunny: agent socket failed \(errno)")
            close(fd)
            return
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listener = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptPending() }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    private func acceptPending() {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            AgentSocket.noSigPipe(client)
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                close(client)
                continue
            }
            DispatchQueue.global(qos: .userInitiated).async { Self.serve(client) }
        }
    }

    private static func serve(_ fd: Int32) {
        defer { close(fd) }
        guard let line = AgentSocket.readLine(fd, limit: 1 << 20) else { return }
        let response: [String: Any]
        if let request = JSON.object(line), let name = request["tool"] as? String {
            let arguments = request["arguments"] as? [String: Any] ?? [:]
            response = AgentTools.call(name, arguments: arguments)
        } else {
            response = AgentTools.failure("Invalid request")
        }
        AgentSocket.writeLine(fd, JSON.data(response))
    }
}
