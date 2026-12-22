import Foundation
import PetCore

/// Fills in the artwork of one companion at a time from SpriteCollab's public repository, the first time it is shown.
/// The installer fetches only the catalog; the full library is 1.7 GB.
@MainActor enum ArtDownload {
    nonisolated static let base = URL(string: "https://raw.githubusercontent.com/PMDCollab/SpriteCollab/master/")!
    private static var queue: [String] = []
    private static var running = false
    private static var failedAt: [String: Date] = [:]

    /// Only the library PokePop keeps in ~/.pokepop; a folder someone pointed it at is left as it is.
    static var enabled: Bool {
        PopPaths.override("NO_DOWNLOAD") == nil
            && Catalog.root.standardizedFileURL == PopPaths.home.appendingPathComponent("SpriteCollab-master").standardizedFileURL
    }

    static func ensure(_ id: String) {
        let marker = Catalog.root.appendingPathComponent("sprite/\(id)/AnimData.xml")
        guard enabled, validID(id), !FileManager.default.fileExists(atPath: marker.path), !queue.contains(id),
              failedAt[id].map({ Date().timeIntervalSince($0) > 300 }) ?? true else { return }
        queue.append(id)
        next()
    }

    private static func next() {
        guard !running, !queue.isEmpty else { return }
        running = true
        let id = queue.removeFirst()
        let root = Catalog.root
        Task.detached {
            let ok = await fetch(id, into: root)
            await MainActor.run {
                running = false
                if ok { SpriteArt.forget(id) } else { failedAt[id] = Date() }
                next()
            }
        }
    }

    static func validID(_ id: String) -> Bool {
        let parts = id.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.count <= 6 && parts.allSatisfy { $0.count == 4 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }
    nonisolated static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 40 && name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII }
    }

    nonisolated private static func get(_ path: String) async -> Data? {
        guard let url = URL(string: path, relativeTo: base) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("PokePop", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 8_000_000 else { return nil }
        return data
    }

    /// Animation sheets first, AnimData.xml last: its presence means the folder is complete.
    nonisolated static func fetch(_ id: String, into root: URL) async -> Bool {
        guard let xml = await get("sprite/\(id)/AnimData.xml"),
              let sheets = try? SpriteSheet.read(xml), !sheets.isEmpty else { return false }
        let sprite = root.appendingPathComponent("sprite/\(id)")
        let fm = FileManager.default
        guard (try? fm.createDirectory(at: sprite, withIntermediateDirectories: true)) != nil else { return false }
        let portrait = root.appendingPathComponent("portrait/\(id)")
        let names = portraitNames(id, root: root).filter(validName)
        if !names.isEmpty { try? fm.createDirectory(at: portrait, withIntermediateDirectories: true) }
        var files = sheets.keys.sorted().filter(validName).map { ("sprite/\(id)/\($0)-Anim.png", sprite.appendingPathComponent("\($0)-Anim.png")) }
        files.append(("sprite/\(id)/credits.txt", sprite.appendingPathComponent("credits.txt")))
        files += names.map { ("portrait/\(id)/\($0).png", portrait.appendingPathComponent("\($0).png")) }
        if !names.isEmpty { files.append(("portrait/\(id)/credits.txt", portrait.appendingPathComponent("credits.txt"))) }
        // A few at a time: one form is about fifty small files.
        await withTaskGroup(of: Void.self) { group in
            var pending = files[...]
            func add() {
                guard let (path, target) = pending.popFirst() else { return }
                group.addTask { if let data = await get(path) { try? data.write(to: target, options: .atomic) } }
            }
            for _ in 0..<8 { add() }
            while await group.next() != nil { add() }
        }
        return (try? xml.write(to: sprite.appendingPathComponent("AnimData.xml"), options: .atomic)) != nil
    }

    /// The expressions tracker.json lists for this form.
    nonisolated static func portraitNames(_ id: String, root: URL) -> [String] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("tracker.json")),
              var node = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
        var entry: [String: Any]?
        for (i, part) in id.split(separator: "/").enumerated() {
            entry = node[String(part)] as? [String: Any]
            guard let e = entry else { return [] }
            if i < id.split(separator: "/").count - 1 { node = e["subgroups"] as? [String: Any] ?? [:] }
        }
        return ((entry?["portrait_files"] as? [String: Any]) ?? [:]).keys.sorted()
    }
}
