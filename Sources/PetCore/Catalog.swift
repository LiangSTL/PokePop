import Foundation

public struct Companion: Codable, Identifiable, Equatable {
    /// SpriteCollab's relative numeric path, including any form, palette and gender.
    public let id: String
    public let name: String
    public let hasSprite: Bool
}

public enum Catalog {
    public static let root: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let path = PopPaths.override("SPRITECOLLAB") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let local = PopPaths.home.appendingPathComponent("SpriteCollab-master")
        if FileManager.default.fileExists(atPath: local.appendingPathComponent("tracker.json").path) { return local }
        return home.appendingPathComponent("Downloads/SpriteCollab-master")
    }()

    private struct Entry: Decodable {
        let name: String
        let subgroups: [String: Entry]
        let sprite_files, portrait_files: [String: Bool]
    }

    static func read(_ data: Data) throws -> [Companion] {
        let tracker = try JSONDecoder().decode([String: Entry].self, from: data)
        var result: [Companion] = []
        func visit(_ entries: [String: Entry], path: String, parent: String) {
            for key in entries.keys.sorted() {
                guard key.utf8.count == 4, key.utf8.allSatisfy({ (48...57).contains($0) }),
                      !(path.isEmpty && key == "0000"), let entry = entries[key] else { continue }
                let id = path + key
                let name = [parent, entry.name.replacingOccurrences(of: "_", with: " ")]
                    .filter { !$0.isEmpty }.joined(separator: " ")
                // Only entries that move: a portrait alone cannot walk, sleep or celebrate.
                if !entry.sprite_files.isEmpty {
                    result.append(Companion(id: id, name: name, hasSprite: !entry.sprite_files.isEmpty))
                }
                visit(entry.subgroups, path: id + "/", parent: name)
            }
        }
        visit(tracker, path: "", parent: "")
        return result
    }

    public static let all: [Companion] = (try? read(Data(contentsOf: root.appendingPathComponent("tracker.json")))) ?? []
    public static let featured = ["0025", "0133", "0094", "0143"].compactMap(companion)
    private static let aliases = ["皮卡丘": "0025", "伊布": "0133", "耿鬼": "0094", "卡比兽": "0143", "卡比獸": "0143"]

    private static func normalized(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
    }
    private static let names = all.map { normalized($0.name) }
    private static let ids = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    /// Its species' names in other languages, and the words that describe it (types, colour, shape, size...).
    private static let described: [(names: [String], words: Set<String>)] = all.map { c in
        let t = Traits.of(c)
        return ((t?.names.values).map { $0.map(normalized) } ?? [], t?.words ?? [])
    }
    private static let vocabulary = described.reduce(into: Set<String>()) { $0.formUnion($1.words) }
    public static func companion(_ input: String) -> Companion? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = Int(key), (1...9999).contains(n) { return ids[String(format: "%04d", n)] }
        let id = aliases[key] ?? key
        if let c = ids[id] { return c }
        let wanted = normalized(key)
        if let i = names.firstIndex(of: wanted) { return all[i] }
        // A name in another language means the species itself, not one of its forms.
        return described.firstIndex { $0.names.contains(wanted) }.flatMap { ids[String(all[$0].id.prefix(4))] }
    }

    /// Searches names in any language, Pokédex numbers, and words that describe it: a type ("fire"), a colour ("pink"),
    /// a shape ("quadruped", "wings"), a habitat ("sea"), a size ("tiny" to "huge"), its category ("mouse") or
    /// "legendary". Every word must match. Matches by name come first.
    public static func find(_ query: String, limit: Int = 12) -> [Companion] {
        let exact = companion(query)
        let words = normalized(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        var byName: [Companion] = [], byTrait: [Companion] = []
        for (i, c) in all.enumerated() {
            let d = described[i]
            let named = words.allSatisfy { w in names[i].contains(w) || c.id.contains(w) || d.names.contains { $0.contains(w) } }
            if named { byName.append(c); continue }
            // A description finds species; their forms are found by name ("Vulpix Alola").
            guard c.id.count == 4 else { continue }
            if words.allSatisfy({ w in names[i].contains(w) || d.names.contains { $0.contains(w) } || d.words.contains(w) }) { byTrait.append(c) }
        }
        // "ghost" means ghost types before Arceus's Ghost form.
        let describing = words.allSatisfy(vocabulary.contains)
        let matches = describing ? byTrait + byName : byName + byTrait
        let sorted = exact.map { c in [c] + matches.filter { $0.id != c.id } } ?? matches
        return Array(sorted.prefix(max(0, limit)))
    }
}

public enum Choice {
    static var file: URL {
        if let path = PopPaths.override("CHOICE") { return URL(fileURLWithPath: path) }
        return PopPaths.home.appendingPathComponent("companion")
    }
    /// The Pokémon chosen, or nil if nobody has chosen yet.
    public static func saved() -> Companion? { (try? String(contentsOf: file, encoding: .utf8)).flatMap(Catalog.companion) }
    public static func load() -> Companion? { saved() ?? Catalog.featured.first ?? Catalog.all.first }
    public static func save(_ c: Companion) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try c.id.write(to: file, atomically: true, encoding: .utf8)
    }
}
