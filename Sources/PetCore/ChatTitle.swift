import Foundation

/// The name a person gave a chat (or the one the app gave it), read from Claude Code's transcript,
/// so the list says "Desktop pet design" instead of the folder the chat happens to run in.
public enum ChatTitle {
    /// Transcripts grow to many megabytes; the title is written again and again, so the end almost always has it.
    static let tail = 512 * 1024, head = 256 * 1024
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: (title: String?, at: Date)] = [:]

    /// Nil when the file is not a transcript, or no title was ever set. Reads a file at most every 20 seconds.
    public static func read(_ path: String, now: Date = Date()) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[path], now.timeIntervalSince(hit.at) < 20 { return hit.title }
        let title = load(path)
        cache[path] = (title, now)
        return title
    }

    static func load(_ path: String) -> String? {
        // Only a Claude Code transcript under the home folder: a hook event names the path, so never read anything else.
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard url.pathExtension == "jsonl", url.path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path + "/"),
              let f = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? f.close() }
        let size = (try? f.seekToEnd()) ?? 0
        try? f.seek(toOffset: size > UInt64(tail) ? size - UInt64(tail) : 0)
        if let t = (try? f.readToEnd()).flatMap(parse) { return t }
        guard size > UInt64(tail) else { return nil }
        try? f.seek(toOffset: 0)
        return (try? f.read(upToCount: head)).flatMap(parse)
    }

    /// The last title in these transcript lines. A title the person typed wins over one the app chose.
    public static func parse(_ data: Data) -> String? {
        var custom: String?, named: String?
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard line.count < 8192, let s = String(data: Data(line), encoding: .utf8),
                  s.contains("\"custom-title\"") || s.contains("\"agent-name\""),
                  let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            if o["type"] as? String == "custom-title", let t = clean(o["customTitle"]) { custom = t }
            if o["type"] as? String == "agent-name", let t = clean(o["agentName"]) { named = t }
        }
        return custom ?? named
    }

    private static func clean(_ v: Any?) -> String? {
        let t = (v as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ") ?? ""
        return t.isEmpty ? nil : String(t.prefix(80))
    }
}
