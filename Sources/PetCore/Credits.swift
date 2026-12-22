import Foundation

private func lines(_ file: String) -> [String] {
    let text = try? String(contentsOf: Catalog.root.appendingPathComponent(file), encoding: .utf8)
    return text?.components(separatedBy: .newlines).filter { !$0.isEmpty } ?? []
}

extension Companion {
    private static let artists: [String: String] = {
        var authors: [String: String] = [:]
        for line in lines("credit_names.txt").dropFirst() {
            let fields = line.components(separatedBy: "\t")
            guard fields.count >= 2 else { continue }
            authors[fields[1]] = ([fields[0]] + fields.dropFirst(2)).filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return authors
    }()

    /// The CLI preserves the complete credit history. The picker groups repeated entries.
    public func credits(detailed: Bool = true) -> String {
        var result = ["SpriteCollab · \(name)"]
        for kind in ["sprite", "portrait"] {
            let path = "\(kind)/\(id)/credits.txt"
            let records = lines(path)
            if records.isEmpty { continue }
            result.append("\n" + (detailed ? path : kind.capitalized))
            var seen = Set<String>()
            for record in records {
                let fields = record.components(separatedBy: "\t")
                if fields.count >= 4 {
                    let artist = Self.artists[fields[1]] ?? fields[1]
                    let label = "\(artist) · \(fields[3])"
                    if detailed || seen.insert(label).inserted { result.append(label) }
                }
                if detailed { result.append(record) }
            }
        }
        if detailed {
            result.append("\nScaled and animated locally by PokePop.")
            result.append("See LICENSE.md, license_history/ and README.md in \(Catalog.root.path).")
        }
        return result.joined(separator: "\n")
    }
}
