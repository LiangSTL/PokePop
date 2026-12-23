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
        case .working(.thinking): return (["Idle"], "Worried")
        case .working(.editing): return (["Attack", "QuickStrike", "Strike"], "Determined")
        case .working(.running): return (["Walk"], "Determined")
        case .working(.searching): return (["Walk", "Idle"], "Inspired")
        case .approval: return (["Hop"], "Surprised")
        // Not LookUp: SpriteCollab draws it from behind, so the Pokémon would turn its back on the person.
        case .question: return (["Idle"], "Stunned")
        case .failed: return (["Hurt", "Pain"], "Pain")
        case .celebrating: return (["Hop", "Pose"], "Joyous")
        case .done: return (["Pose", "Idle"], "Happy")
        case .asleep: return (["Sleep"], "Sigh")
        }
    }
}

/// One step of a routine: an animation, which way it faces, for how long, and where it walks.
struct Beat {
    var actions: [String]
    var facing: SpriteMotion.Facing
    var seconds: Double
    /// A walk goes from `from` to `to`; any other step stays where the last walk ended.
    var from: Double? = nil, to: Double? = nil
    /// How fast the animation plays.
    var speed = 1.0

    /// Turned aside, it holds the first frame: some idles hop, and from an angle a hop can look like lying down.
    static func stand(_ seconds: Double, _ facing: SpriteMotion.Facing = .front, speed: Double = 1) -> Beat {
        Beat(actions: ["Idle"], facing: facing, seconds: seconds, speed: facing == .front ? speed : 0)
    }
    static func act(_ actions: [String], _ seconds: Double, _ facing: SpriteMotion.Facing = .front, speed: Double = 1) -> Beat {
        Beat(actions: actions, facing: facing, seconds: seconds, speed: speed)
    }
    /// Walks at `pace` pixels a second, facing the way it goes.
    static func walk(_ from: Double, _ to: Double, pace: Double, speed: Double = 1) -> Beat {
        Beat(actions: ["Walk", "Idle"], facing: to > from ? .right : .left, seconds: abs(to - from) / pace, from: from, to: to, speed: speed)
    }
}

/// What a Pokémon does in each mood: a few short routines played in turn, each starting and ending where it stands.
///
/// The kind of movement tells the state at a glance, and variety stays inside it:
/// - busy (thinking, searching, running, editing): it moves about, glancing aside, and never bounces at the person;
/// - needs the person: it faces them and bounces, constantly for an approval and now and then for an answer;
/// - finished: a happy pose, then it relaxes;
/// - nothing to report (idle): anything goes, because there is nothing to tell.
enum Choreography {
    /// SpriteCollab draws these from behind, or spinning through a back view, or as a flash with no Pokémon.
    static let unseen: Set<String> = ["LookUp", "Sit", "Rotate", "Twirl", "Shock"]

    static func routines(_ mood: Mood) -> [[Beat]] {
        typealias B = Beat
        switch mood {
        case .idle:
            let glance: [B] = [.stand(4), .stand(1.6, .downRight), .stand(2.4), .stand(1.6, .downLeft)]
            let stroll: [B] = [.stand(2.5), .walk(0, 36, pace: 24), .stand(2, .downRight), .walk(36, -20, pace: 24),
                               .stand(1.5, .downLeft), .walk(-20, 0, pace: 24), .stand(1)]
            let stretch: [B] = [.stand(3), .act(["DeepBreath", "Idle"], 2.06), .stand(2.5)]
            let snack: [B] = [.stand(2.5), .act(["Eat", "Idle"], 1.41), .stand(2)]
            return [glance, stroll, glance, stretch, stroll, snack]
        case .working(.thinking):
            let wide: [B] = [.walk(0, 28, pace: 22, speed: 0.7), .stand(1.4, .downRight), .walk(28, -28, pace: 22, speed: 0.7),
                             .stand(1.4, .downLeft), .walk(-28, 0, pace: 22, speed: 0.7)]
            let short: [B] = [.walk(0, -16, pace: 22, speed: 0.7), .stand(1.8, .downLeft), .walk(-16, 16, pace: 22, speed: 0.7),
                              .stand(1.2, .downRight), .walk(16, 0, pace: 22, speed: 0.7)]
            return [wide, short]
        case .working(.searching):
            let sweep: [B] = [.walk(0, 44, pace: 55), .stand(0.9, .downRight), .walk(44, -44, pace: 55),
                              .stand(0.9, .downLeft), .walk(-44, 0, pace: 55)]
            let peek: [B] = [.walk(0, -30, pace: 55), .stand(0.6, .downLeft), .walk(-30, 30, pace: 55),
                             .stand(0.6, .downRight), .walk(30, 0, pace: 55)]
            return [sweep, peek]
        case .working(.running):
            let dash: [B] = [.walk(0, 44, pace: 55), .walk(44, -44, pace: 55), .walk(-44, 0, pace: 55)]
            let jog: [B] = [.walk(0, -24, pace: 40), .walk(-24, 24, pace: 40), .walk(24, 0, pace: 40)]
            return [dash, dash, jog]
        case .working(.editing):
            let tap = ["Attack", "QuickStrike", "Strike"]
            return [[.act(tap, 3, .left, speed: 0.45)],
                    [.stand(0.8, .downLeft), .act(tap, 2.4, .right, speed: 0.45), .stand(0.6, .downRight)]]
        case .approval:
            return [[.act(["Hop"], 1.8, speed: 0.45)]]
        case .question:
            // Waiting for an answer: facing the person, still, with a light bounce now and then. No nodding.
            return [[.stand(3), .act(["Hop", "Idle"], 1, speed: 0.8)]]
        case .done:
            return [[.act(["Pose", "Hop", "Idle"], 1.48, speed: 0.5), .stand(3), .stand(1.4, .downRight), .stand(2)],
                    [.act(["Appeal", "Pose", "Hop", "Idle"], 1.5, speed: 0.6), .stand(3), .stand(1.4, .downLeft), .stand(2)]]
        case .celebrating:
            return [[.act(["Hop"], 1.6, speed: 0.7), .act(["Pose", "Hop"], 1.06, speed: 0.7),
                     .act(["Hop"], 1.15, speed: 0.7), .act(["Appeal", "Pose", "Hop"], 1.5, speed: 0.7)]]
        case .failed:
            return [[.act(["Hurt", "Pain"], 1.6, speed: 0.25), .stand(2, .downLeft, speed: 0.6), .stand(1.4, speed: 0.6)]]
        case .asleep:
            return [[.act(["Sleep"], 10)]]
        }
    }

    static func beats(_ mood: Mood) -> [Beat] { routines(mood).flatMap { $0 } }
}

/// Position and animation clock are local to each step, so a move starts at its first frame.
public struct SpriteMotion {
    /// SpriteCollab rows run counterclockwise from the front: down, down-right, right, up-right, up, up-left, left, down-left.
    public enum Facing: Int { case front = 0, downRight = 1, right = 2, left = 6, downLeft = 7 }
    public var facing = Facing.front
    public var x = 0.0
    public var time: Double
    public var actions: [String]

    /// How long a mood takes before its routines repeat.
    public static func period(_ mood: Mood) -> Double { Choreography.beats(mood).reduce(0) { $0 + $1.seconds } }

    /// `lively: false` plays the mood's first move on the spot, for an egg.
    public init(_ mood: Mood, elapsed: Double, still: Bool = false, lively: Bool = true) {
        let t = still || !elapsed.isFinite ? 0 : max(0, elapsed)
        actions = mood.localArt.actions
        time = t
        guard lively else { return }
        let beats = Choreography.beats(mood)
        var local = t.truncatingRemainder(dividingBy: Self.period(mood)), here = 0.0
        for (i, beat) in beats.enumerated() {
            if local >= beat.seconds && i < beats.count - 1 {
                local -= beat.seconds
                here = beat.to ?? here
                continue
            }
            actions = beat.actions
            facing = beat.facing
            time = min(local, beat.seconds) * beat.speed
            if let from = beat.from, let to = beat.to { here = from + (to - from) * min(local / beat.seconds, 1) }
            x = here.rounded()
            return
        }
    }
}
