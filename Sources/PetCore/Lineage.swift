import Foundation

/// Who evolves from whom, read from PokeAPI's pokemon_species.csv, which is kept on this Mac like the sprites.
/// Without it every Pokémon is a line of one: it still hatches, it just never evolves.
public struct Lineage {
    public static let file: URL = {
        if let path = PopPaths.override("EVOLUTIONS") { return URL(fileURLWithPath: path) }
        return PopPaths.home.appendingPathComponent("pokemon_species.csv")
    }()
    public static let shared = Lineage((try? String(contentsOf: file, encoding: .utf8)) ?? "")

    /// Species number to the species it evolves from.
    let parent: [Int: Int]
    let children: [Int: [Int]]

    public init(_ csv: String) {
        var parent: [Int: Int] = [:], children: [Int: [Int]] = [:]
        let rows = csv.split(whereSeparator: \.isNewline).map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        if let head = rows.first, let id = head.firstIndex(of: "id"), let from = head.firstIndex(of: "evolves_from_species_id") {
            for r in rows.dropFirst() where r.count > max(id, from) {
                guard let s = Int(r[id]), let p = Int(r[from]) else { continue }
                parent[s] = p
                children[p, default: []].append(s)
            }
        }
        self.parent = parent
        self.children = children.mapValues { $0.sorted() }
    }

    /// The species from the first stage up to this one.
    public func ancestry(of s: Int) -> [Int] {
        var path = [s], seen: Set<Int> = [s]
        while let p = parent[path[0]], seen.insert(p).inserted { path.insert(p, at: 0) }
        return path
    }

    public func next(after s: Int) -> [Int] { children[s] ?? [] }

    /// Stages in the longest line that passes through this species.
    public func stages(through s: Int) -> Int {
        func depth(_ s: Int) -> Int { 1 + (next(after: s).map(depth).max() ?? 0) }
        return ancestry(of: s).count - 1 + depth(s)
    }
}

/// One companion's line of evolution: the egg, then each stage the person has reached or chosen.
public struct Line: Equatable {
    /// The first species, which names the line in the saved progress.
    public let key: String
    /// Species from the first stage on. Stops before a branch the person has not chosen yet.
    public let path: [Int]
    public let stages: Int
    /// The exact entry the person chose, shown whenever its species is shown, so forms and colours are kept.
    public let chosen: Companion

    public static let egg = Companion(id: "0000/0004", name: "Egg", hasSprite: true)

    public init(for chosen: Companion, lineage: Lineage = .shared, known: (Int) -> Bool = { Catalog.companion(String(format: "%04d", $0)) != nil }) {
        let s = chosen.species
        var path = lineage.ancestry(of: s).filter(known)
        if path.last != s { path.append(s) }
        // Carry on through stages that have only one way forward.
        while let last = path.last {
            let next = lineage.next(after: last).filter(known)
            guard next.count == 1 else { break }
            path.append(next[0])
        }
        self.chosen = chosen
        self.path = path
        key = String(format: "%04d", path[0])
        stages = max(path.count, lineage.ancestry(of: s).filter(known).count - 1 + Self.depth(s, lineage, known))
    }

    private static func depth(_ s: Int, _ l: Lineage, _ known: (Int) -> Bool) -> Int {
        1 + (l.next(after: s).filter(known).map { depth($0, l, known) }.max() ?? 0)
    }

    /// Which stage the chosen entry sits at, counting the egg as 0.
    public var chosenStage: Int { (path.firstIndex(of: chosen.species) ?? 0) + 1 }

    /// What to show at a stage. A stage past an unchosen branch shows the last one reached.
    public func companion(at stage: Int) -> Companion {
        guard stage > 0, let s = path.prefix(stage).last else { return Self.egg }
        if s == chosen.species { return chosen }
        return Catalog.companion(String(format: "%04d", s)) ?? chosen
    }

    /// The ways forward when the person must choose before the next stage.
    public func branches(at stage: Int, lineage: Lineage = .shared, known: (Int) -> Bool = { Catalog.companion(String(format: "%04d", $0)) != nil }) -> [Int] {
        guard stage > path.count, let last = path.last else { return [] }
        return lineage.next(after: last).filter(known)
    }
}

extension Companion {
    /// The national Pokédex number, the first part of the SpriteCollab path.
    public var species: Int { Int(id.prefix(4)) ?? 0 }
    public var isEgg: Bool { id == Line.egg.id }
}
