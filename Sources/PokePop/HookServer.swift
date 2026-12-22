import Foundation
import PetCore

/// A tiny HTTP server on a Unix socket that only this macOS user can open.
/// Permission requests stay open until `respond` is called or the caller goes away.
final class HookServer {
    final class Connection {
        private var fd: Int32
        private let lock = NSLock()
        init(fd: Int32) { self.fd = fd }

        func respond(_ body: Data = Data()) {
            lock.lock(); defer { lock.unlock() }
            guard fd >= 0 else { return }
            var out = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
            out.append(body)
            out.withUnsafeBytes { raw in
                var sent = 0
                while sent < raw.count {
                    let n = write(fd, raw.baseAddress! + sent, raw.count - sent)
                    if n <= 0 { break }
                    sent += n
                }
            }
            close(fd); fd = -1
        }

        /// True once the other side hung up, for example because the person answered in Claude.
        func callerIsGone() -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard fd >= 0 else { return true }
            var b: UInt8 = 0
            let n = recv(fd, &b, 1, MSG_PEEK | MSG_DONTWAIT)
            return n == 0 || (n < 0 && errno != EAGAIN && errno != EWOULDBLOCK)
        }
    }

    static let maxBody = 32 * 1024 * 1024
    let path: String
    private let onEvent: ([String: Any], Connection, Bool) -> Void
    private var listener: Int32 = -1

    /// `onEvent` also learns whether a real agent sent the event; only those earn experience.
    init(path: String, onEvent: @escaping ([String: Any], Connection, Bool) -> Void) {
        self.path = path; self.onEvent = onEvent
    }

    enum Failure: Error { case alreadyRunning, socket(String) }

    func start() throws {
        signal(SIGPIPE, SIG_IGN)
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw Failure.socket("path too long") }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        func with(_ f: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
            withUnsafePointer(to: &addr) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
        }
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        let alive = with { connect(probe, $0, $1) } == 0
        close(probe)
        if alive { throw Failure.alreadyRunning }
        unlink(path)

        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0, with({ bind(listener, $0, $1) }) == 0, chmod(path, 0o600) == 0, listen(listener, 64) == 0
        else { throw Failure.socket(String(cString: strerror(errno))) }
        let fd = listener
        Thread.detachNewThread { [weak self] in
            while true {
                let c = accept(fd, nil, nil)
                if c < 0 { if errno == EINTR { continue }; return }
                // Requests are read one at a time so events keep the order they were sent in.
                self?.read(c)
            }
        }
    }

    private func read(_ fd: Int32) {
        var limit = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        let conn = Connection(fd: fd)
        let app = Provenance.peer(fd).flatMap(Provenance.agentHook)
        var data = Data(), buf = [UInt8](repeating: 0, count: 65536)
        var bodyStart: Int?, length = 0, host: String?
        while true {
            if bodyStart == nil, let r = data.range(of: Data("\r\n\r\n".utf8)) {
                bodyStart = r.upperBound
                for line in String(decoding: data[..<r.lowerBound], as: UTF8.self).components(separatedBy: "\r\n") {
                    let lower = line.lowercased()
                    if lower.hasPrefix("content-length:") { length = Int(line.dropFirst(15).trimmingCharacters(in: .whitespaces)) ?? 0 }
                    if lower.hasPrefix("x-host-session:") { host = line.dropFirst(15).trimmingCharacters(in: .whitespaces) }
                }
                guard (0...Self.maxBody).contains(length) else { conn.respond(); return }
            }
            if let s = bodyStart, data.count >= s + length { break }
            let n = recv(fd, &buf, buf.count, 0)
            guard n > 0 else { conn.respond(); return }
            data.append(buf, count: n)
        }
        let body = data.subdata(in: bodyStart!..<(bodyStart! + length))
        guard var e = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { conn.respond(); return }
        e[AgentApp.key] = app?.rawValue
        if let host, !host.isEmpty { e[Session.hostKey] = host }
        onEvent(e, conn, app != nil)
    }

    func stop() { if listener >= 0 { close(listener); unlink(path) } }
}
