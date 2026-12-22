import AppKit
import PetCore

/// The Pokémon's own cry, for the moments worth hearing about.
/// Nothing is shipped: each cry is downloaded the first time it is needed and kept in ~/.pokepop/cries.
@MainActor enum Cry {
    enum Moment: String, CaseIterable {
        case needsYou, finished, levelUp, evolved
        var title: String {
            switch self {
            case .needsYou: "When an Agent Needs You"
            case .finished: "When a Task Finishes"
            case .levelUp: "When It Levels Up"
            case .evolved: "When It Hatches or Evolves"
            }
        }
        var key: String { "cry." + rawValue }
    }
    static let mutedKey = "cry.muted"

    /// Only the running pet makes sound; the self-test, the sheets and the demo stay silent.
    static var enabled = false
    static var muted: Bool {
        get { UserDefaults.standard.bool(forKey: mutedKey) }
        set { UserDefaults.standard.set(newValue, forKey: mutedKey) }
    }
    /// Finished tasks come often when several agents run, so that one starts off; the rare moments start on.
    static func isOn(_ m: Moment) -> Bool { UserDefaults.standard.object(forKey: m.key) as? Bool ?? (m != .finished) }
    /// A cry is a nudge, not an alarm.
    static let volume: Float = 0.3
    static func set(_ m: Moment, _ on: Bool) { UserDefaults.standard.set(on, forKey: m.key) }

    nonisolated static let base = URL(string: "https://play.pokemonshowdown.com/audio/cries/")!
    static var folder: URL { PopPaths.home.appendingPathComponent("cries", isDirectory: true) }
    private static var playing: NSSound?
    private static var lastAt = Date.distantPast
    private static var fetching: Set<String> = []
    private static var failedAt: [String: Date] = [:]

    /// `moment` nil is the person asking for it with a double-click, which plays even when the moments are off.
    static func play(_ who: Companion, for moment: Moment?) {
        guard enabled, !who.isEgg, let name = showdownName(who) else { return }
        if let moment {
            guard !muted, isOn(moment) else { return }
            // Several things often happen close together, such as a finished turn that also levels up: one cry is enough.
            guard Date().timeIntervalSince(lastAt) > (moment == .evolved ? 1.5 : 20) else { return }
        }
        let file = folder.appendingPathComponent(name + ".mp3")
        if FileManager.default.fileExists(atPath: file.path) {
            lastAt = Date()
            playing?.stop()
            playing = NSSound(contentsOf: file, byReference: true)
            playing?.volume = volume
            playing?.play()
        } else {
            fetch(name, to: file, thenPlay: who, for: moment)
        }
    }

    /// Fetched once; the cry plays only if it arrives quickly, so a slow download never sounds late.
    private static func fetch(_ name: String, to file: URL, thenPlay who: Companion, for moment: Moment?) {
        guard PopPaths.override("NO_DOWNLOAD") == nil, !fetching.contains(name),
              failedAt[name].map({ Date().timeIntervalSince($0) > 300 }) ?? true else { return }
        fetching.insert(name)
        let asked = Date(), folder = folder
        Task.detached {
            var ok = false
            var req = URLRequest(url: base.appendingPathComponent(name + ".mp3"), timeoutInterval: 15)
            req.setValue("PokePop", forHTTPHeaderField: "User-Agent")
            if let (data, response) = try? await URLSession.shared.data(for: req),
               (response as? HTTPURLResponse)?.statusCode == 200, data.count > 500, data.count < 2_000_000 {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                ok = (try? data.write(to: file, options: .atomic)) != nil
            }
            let saved = ok
            await MainActor.run {
                fetching.remove(name)
                if !saved { failedAt[name] = Date(); return }
                if Date().timeIntervalSince(asked) < 4 { play(who, for: moment) }
            }
        }
    }

    /// Showdown names cries after the species in plain letters: "Mr. Mime" is mrmime, "Nidoran♀" is nidoranf.
    static func showdownName(_ who: Companion) -> String? {
        let species = Catalog.companion(String(who.id.prefix(4)))?.name ?? who.name
        let plain = species.replacingOccurrences(of: "♀", with: "f").replacingOccurrences(of: "♂", with: "m")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let name = String(plain.unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init))
        return name.isEmpty || name.count > 40 ? nil : name
    }
}
