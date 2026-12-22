import Foundation
import CryptoKit
import PetCore

/// Tells hook events sent by an agent apart from events anyone could send by hand.
/// A real hook is curl, started by the plugin's send.sh, started directly by the agent.
/// A command typed in a terminal, or run by an agent's shell tool, has a shell in between.
enum Provenance {
    /// Agents whose hooks earn experience, by how their program can be recognised.
    /// Add one here when PokePop supports its hooks.
    static func agent(path: String, arguments: [String]) -> AgentApp? {
        let name = (path as NSString).lastPathComponent
        if name == "claude"                                          // the desktop app, Homebrew
            || path.contains("/.local/share/claude/versions/")       // the native installer names the program by its version
            || arguments.contains(where: { $0.contains("@anthropic-ai/claude-code") }) { return .claude } // npm, run by node
        if name == "codex"                                           // the ChatGPT app, Homebrew, the standalone CLI
            || arguments.contains(where: { $0.contains("@openai/codex") }) { return .codex } // npm, run by node
        if path.contains("/Cursor.app/Contents/") || name == "cursor-agent" { return .cursor } // the editor and its CLI
        return nil
    }

    static func peer(_ fd: Int32) -> pid_t? {
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        return getsockopt(fd, 0 /* SOL_LOCAL */, 0x002 /* LOCAL_PEERPID */, &pid, &size) == 0 && pid > 0 ? pid : nil
    }

    /// The agent whose own hook sent this, or nil for anything else, such as a command typed by hand.
    static func agentHook(_ pid: pid_t) -> AgentApp? {
        func isSender(_ p: pid_t) -> Bool { arguments(of: p).contains(where: { $0.hasSuffix("/hooks/send.sh") }) }
        guard var sender = parent(of: pid), isSender(sender) else { return nil }
        // A subshell of the script may sit between it and curl.
        if let up = parent(of: sender), isSender(up) { sender = up }
        guard let agent = parent(of: sender), let path = executable(of: agent) else { return nil }
        return Self.agent(path: path, arguments: arguments(of: agent))
    }

    static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let p = info.kp_eproc.e_ppid
        return p > 1 ? p : nil
    }

    static func executable(of pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        return proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : nil
    }

    static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return [] }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        // After argc: the executable path, padding, then argc strings.
        let parts = buf[4..<size].split(separator: 0, omittingEmptySubsequences: true).map { String(decoding: $0, as: UTF8.self) }
        return Array(parts.dropFirst().prefix(argc))
    }
}

/// Keeps experience on disk, signed with a key that lives in the login keychain.
final class GrowthStore {
    // Keep the original Keychain identifier so existing signed saves remain valid.
    static let service = "AgentPet growth key"
    let file: URL
    let persists: Bool
    private let key: SymmetricKey?
    private(set) var restored = false

    /// `persists` false keeps experience in memory only, for tests. `createKey` false only reads, for the command line.
    init(home: URL = PopPaths.home, persists: Bool = true, createKey: Bool = true) {
        file = home.appendingPathComponent("growth.json")
        self.persists = persists
        key = persists ? Self.loadKey(create: createKey) : nil
    }

    /// What is saved now, or nil if nothing valid is.
    func read() -> Growth? {
        guard let key else { return nil }
        return [file, backup].lazy.compactMap { (try? Data(contentsOf: $0)).flatMap { Seal.open($0, key: key) } }.first
    }

    private var backup: URL { file.deletingPathExtension().appendingPathExtension("backup.json") }

    /// The saved growth, the last good copy if the file was changed, or a new start.
    /// `start` gives the growth for someone who never had any, keeping the stage they had already chosen.
    func load(start: () -> Growth) -> Growth {
        guard let key else { return Growth() }
        if let d = try? Data(contentsOf: file), let g = Seal.open(d, key: key) { return g }
        let existed = FileManager.default.fileExists(atPath: file.path)
        if let d = try? Data(contentsOf: backup), let g = Seal.open(d, key: key) { restored = existed; return g }
        if existed { restored = true; return Growth() }
        if Self.keyIsNew { return start() }
        return Growth()
    }

    func save(_ g: Growth) {
        guard persists, let key, let d = try? Seal.seal(g, key: key) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let old = try? Data(contentsOf: file), Seal.open(old, key: key) != nil { try? old.write(to: backup, options: .atomic) }
        try? d.write(to: file, options: .atomic)
    }

    /// Set when this run made the key, which means experience never existed on this Mac.
    nonisolated(unsafe) private static var keyIsNew = false

    /// Read and written with Apple's security tool, so that every rebuilt copy of PokePop can use it without a password prompt.
    static func loadKey(create: Bool) -> SymmetricKey? {
        if let k = security(["find-generic-password", "-s", service, "-a", NSUserName(), "-w"]), let d = Data(base64Encoded: k) { return SymmetricKey(data: d) }
        guard create else { return nil }
        let fresh = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64EncodedString()
        guard security(["add-generic-password", "-A", "-s", service, "-a", NSUserName(), "-l", "PokePop", "-w", fresh]) != nil else { return nil }
        keyIsNew = true
        return Data(base64Encoded: fresh).map { SymmetricKey(data: $0) }
    }

    private static func security(_ args: [String]) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = args
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }
}
