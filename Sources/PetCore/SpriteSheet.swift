import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A SpriteCollab animation has one column per duration and one or eight directions.
public struct SpriteSheet {
    public let name: String
    public let width, height: Int
    let durations: [Int]
    public var frameCount: Int { durations.count }

    public static func read(_ data: Data) throws -> [String: SpriteSheet] {
        guard data.count <= 1_000_000, let text = String(data: data, encoding: .utf8),
              !text.contains("<!DOCTYPE") else { throw CocoaError(.fileReadCorruptFile) }
        let document = try XMLDocument(xmlString: text, options: .nodeLoadExternalEntitiesNever)
        let animations = document.rootElement()?.elements(forName: "Anims").first?.elements(forName: "Anim") ?? []
        var sheets: [String: SpriteSheet] = [:]
        var aliases: [String: String] = [:]
        for anim in animations {
            func value(_ key: String) -> String {
                anim.elements(forName: key).first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            let name = value("Name")
            guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber }) else { continue }
            if !value("CopyOf").isEmpty { aliases[name] = value("CopyOf"); continue }
            guard let w = Int(value("FrameWidth")), let h = Int(value("FrameHeight")),
                  (1...512).contains(w), (1...512).contains(h),
                  let list = anim.elements(forName: "Durations").first else { continue }
            let ticks = list.elements(forName: "Duration").map { Int(($0.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 }
            guard (1...256).contains(ticks.count), ticks.allSatisfy({ (1...3600).contains($0) }) else { continue }
            sheets[name] = SpriteSheet(name: name, width: w, height: h, durations: ticks)
        }
        for (name, target) in aliases {
            var key = target, seen: Set<String> = [name]
            while let next = aliases[key], seen.insert(key).inserted { key = next }
            sheets[name] = sheets[key]
        }
        return sheets
    }

    public func accepts(width pixels: Int, height rows: Int) -> Bool {
        pixels == width * durations.count && (rows == height || rows == 8 * height)
    }

    public func column(at time: Double) -> Int {
        let period = durations.reduce(0, +)
        let seconds = time.isFinite ? max(0, time) : 0
        var tick = Int(seconds.truncatingRemainder(dividingBy: Double(period) / 60) * 60) % period
        var column = 0
        while tick >= durations[column] {
            tick -= durations[column]
            column += 1
        }
        return column
    }
}

extension Mood {
    public var localArt: (actions: [String], portrait: String) {
        switch self {
        case .idle: return (["Idle"], "Normal")
        case .working(.thinking): return (["Nod", "Idle"], "Worried")
        case .working(.editing): return (["Attack", "QuickStrike", "Strike"], "Determined")
        case .working(.running): return (["Walk"], "Determined")
        case .working(.searching): return (["Walk", "Idle"], "Inspired")
        case .approval: return (["Hop", "Shock"], "Surprised")
        // Not LookUp: SpriteCollab draws it from behind, so the Pokémon would turn its back on the person.
        case .question: return (["Nod", "Idle"], "Stunned")
        case .failed: return (["Hurt", "Pain"], "Pain")
        case .celebrating: return (["Hop", "Pose", "Twirl"], "Joyous")
        case .done: return (["Pose", "Nod", "Idle"], "Happy")
        case .asleep: return (["Sleep", "Sit"], "Sigh")
        }
    }
}

/// Position and animation clock are local to a mood, so short tool calls start at frame zero.
public struct SpriteMotion {
    /// SpriteCollab rows run counterclockwise from the front: down, down-right, right, up-right, up, up-left, left, down-left.
    public enum Facing: Int { case front = 0, right = 2, left = 6 }
    public var facing = Facing.front
    public var x = 0.0
    public var time: Double
    public var actions: [String]

    public init(_ mood: Mood, elapsed: Double, still: Bool = false) {
        let t = still || !elapsed.isFinite ? 0 : max(0, elapsed)
        time = t
        actions = mood.localArt.actions
        switch mood {
        case .working(let activity) where activity != .editing:
            let walk = activity == .thinking ? 2.4 : 1.6
            let pause = activity == .running ? 0.0 : activity == .thinking ? 1.5 : 0.9
            let leg = walk + pause
            let phase = (t + walk / 2).truncatingRemainder(dividingBy: 2 * leg)
            let step = phase.truncatingRemainder(dividingBy: leg)
            let sign = phase < leg ? 1.0 : -1.0
            x = (sign * (min(step / walk, 1) * 2 - 1) * (activity == .thinking ? 28 : 44)).rounded()
            if step < walk {
                facing = sign > 0 ? .right : .left
                actions = ["Walk", "Idle"]
                time = t * (activity == .thinking ? 0.7 : 1)
            } else {
                time = step - walk
                actions = ["Nod", "Idle"]
            }
        case .working(.editing):
            facing = .left
            time = t * 0.45
        case .approval, .celebrating:
            time = t * (mood == .approval ? 0.45 : 0.7)
        case .failed:
            time = t * 0.25
        default: break
        }
    }
}
