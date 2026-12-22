import Foundation

/// What a Pokémon is like, so an agent can match "something small and pink" or "a ghost" to real Pokémon.
/// Read from PokeAPI's tables, which the installer keeps next to pokemon_species.csv. Without them it is empty.
public struct Traits: Codable, Equatable {
    public var types: [String] = []
    public var color: String?
    /// Body shape, for example quadruped (four legs), wings, ball (just a head) or humanoid.
    public var shape: String?
    public var habitat: String?
    /// Its Pokédex category, for example "Mouse Pokémon".
    public var category: String?
    /// tiny, small, medium, large or huge, from its height.
    public var size: String?
    public var heightMeters: Double?
    public var weightKilograms: Double?
    public var generation: Int?
    public var legendary = false
    public var mythical = false
    public var baby = false
    /// Its name in other languages, keyed by language code, so a name in any language finds it.
    public var names: [String: String] = [:]

    /// Species number to its traits.
    public static let shared: [Int: Traits] = {
        let dir = Lineage.file.deletingLastPathComponent()
        func read(_ name: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        return parse(species: read("pokemon_species.csv"), pokemon: read("pokemon.csv"),
                     types: read("pokemon_types.csv"), names: read("pokemon_species_names.csv"))
    }()

    public static func of(_ c: Companion) -> Traits? { Int(c.id.prefix(4)).flatMap { shared[$0] } }

    static let typeNames = ["normal", "fighting", "flying", "poison", "ground", "rock", "bug", "ghost", "steel",
                            "fire", "water", "grass", "electric", "psychic", "ice", "dragon", "dark", "fairy"]
    static let colors = ["black", "blue", "brown", "gray", "green", "pink", "purple", "red", "white", "yellow"]
    static let shapes = ["ball", "squiggle", "fish", "arms", "blob", "upright", "legs", "quadruped", "wings",
                         "tentacles", "heads", "humanoid", "bug wings", "armor"]
    static let habitats = ["cave", "forest", "grassland", "mountain", "rare", "rough terrain", "sea", "urban", "waters edge"]
    static let languages = [1: "ja-Hrkt", 3: "ko", 4: "zh-Hant", 5: "fr", 6: "de", 7: "es", 8: "it", 11: "ja", 12: "zh-Hans"]

    static func size(_ meters: Double) -> String {
        switch meters { case ..<0.5: "tiny"; case ..<1: "small"; case ..<2: "medium"; case ..<4: "large"; default: "huge" }
    }

    static func parse(species: String, pokemon: String, types: String, names: String) -> [Int: Traits] {
        func rows(_ csv: String) -> (head: [String: Int], rows: [[Substring]]) {
            let lines = csv.split(whereSeparator: \.isNewline).map { $0.split(separator: ",", omittingEmptySubsequences: false) }
            guard let first = lines.first else { return ([:], []) }
            return (Dictionary(first.enumerated().map { (String($1), $0) }, uniquingKeysWith: { a, _ in a }), Array(lines.dropFirst()))
        }
        func pick<T>(_ list: [T], _ field: Substring?) -> T? { field.flatMap { Int($0) }.flatMap { list.indices.contains($0 - 1) ? list[$0 - 1] : nil } }

        var out: [Int: Traits] = [:]
        let s = rows(species)
        for r in s.rows {
            func f(_ k: String) -> Substring? { s.head[k].flatMap { r.indices.contains($0) ? r[$0] : nil } }
            guard let id = f("id").flatMap({ Int($0) }) else { continue }
            var t = Traits()
            t.color = pick(colors, f("color_id"))
            t.shape = pick(shapes, f("shape_id"))
            t.habitat = pick(habitats, f("habitat_id"))
            t.generation = f("generation_id").flatMap { Int($0) }
            t.legendary = f("is_legendary") == "1"
            t.mythical = f("is_mythical") == "1"
            t.baby = f("is_baby") == "1"
            out[id] = t
        }
        // The default form of each species has the species' own number.
        let p = rows(pokemon)
        for r in p.rows {
            func f(_ k: String) -> Substring? { p.head[k].flatMap { r.indices.contains($0) ? r[$0] : nil } }
            guard let id = f("id").flatMap({ Int($0) }), id == f("species_id").flatMap({ Int($0) }), out[id] != nil else { continue }
            if let h = f("height").flatMap({ Double($0) }) { out[id]?.heightMeters = h / 10; out[id]?.size = size(h / 10) }
            if let w = f("weight").flatMap({ Double($0) }) { out[id]?.weightKilograms = w / 10 }
        }
        let ty = rows(types)
        for r in ty.rows {
            func f(_ k: String) -> Substring? { ty.head[k].flatMap { r.indices.contains($0) ? r[$0] : nil } }
            guard let id = f("pokemon_id").flatMap({ Int($0) }), out[id] != nil, let name = pick(typeNames, f("type_id")) else { continue }
            out[id]?.types.append(name)
        }
        let n = rows(names)
        for r in n.rows {
            func f(_ k: String) -> Substring? { n.head[k].flatMap { r.indices.contains($0) ? r[$0] : nil } }
            guard let id = f("pokemon_species_id").flatMap({ Int($0) }), out[id] != nil,
                  let lang = f("local_language_id").flatMap({ Int($0) }) else { continue }
            if lang == 9, let g = f("genus"), !g.isEmpty { out[id]?.category = String(g) }
            if let code = languages[lang], let name = f("name"), !name.isEmpty { out[id]?.names[code] = String(name) }
        }
        return out
    }

    /// Single words a search can match: types, colour, shape, habitat, size, category and rarity.
    var words: Set<String> {
        var w = Set(types)
        for part in [color, shape, habitat, size].compactMap({ $0 }) { w.formUnion(part.split(separator: " ").map(String.init)) }
        if let c = category {
            w.formUnion(c.lowercased().split(separator: " ").map(String.init).filter { !["pokémon", "pokemon", "legendary", "mythical"].contains($0) })
        }
        if legendary { w.insert("legendary") }
        if mythical { w.insert("mythical") }
        if baby { w.insert("baby") }
        return w
    }
}
