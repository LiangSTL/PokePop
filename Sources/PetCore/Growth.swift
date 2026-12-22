import Foundation
import CryptoKit

/// Experience and evolution. Points come only from work an agent really did, and one day can give each Pokémon only so many,
/// so nobody can grow a companion faster than a person who uses their agents a lot every day.
public struct Growth: Codable, Equatable {
    public static let dailyCap = 300
    public static let perTurn = 10, perMinute = 1, maxMinutes = 30, perApproval = 2, firstSessionOfDay = 5
    /// An egg hatches only after this long on the desktop, as well as at its level, so there is time to meet it first.
    public static let incubation: TimeInterval = 10 * 60
    /// A clock set back further than this earns nothing until real time catches up.
    static let clockSlack: TimeInterval = 10 * 60

    /// Points per line of evolution, so switching companion never loses any.
    public private(set) var points: [String: Int] = [:]
    /// The last stage the person agreed to, per line. Hatching needs no agreement; evolving does.
    public private(set) var agreed: [String: Int] = [:]
    /// The exact Pokémon the person chose for each line, so a line that splits or a special form comes back as it was.
    public private(set) var picked: [String: String] = [:]
    /// When each new line's egg first appeared. Lines from before this existed have none and hatch by level alone.
    public private(set) var laid: [String: Date] = [:]
    private(set) var day = ""
    /// Points earned today, per line: each Pokémon has its own daily limit, so switching never leaves the new one with nothing.
    public private(set) var earnedToday: [String: Int] = [:]
    private(set) var lastSeen = Date.distantPast
    private(set) var greeted = ""
    /// When each session's turn began. Not saved: a turn that spans a restart earns only its base points.
    private var started: [String: Date] = [:]

    enum CodingKeys: String, CodingKey { case points, agreed, picked, laid, day, earnedToday, lastSeen, greeted }

    public init() {}

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        points = try c.decode([String: Int].self, forKey: .points)
        agreed = try c.decodeIfPresent([String: Int].self, forKey: .agreed) ?? [:]
        picked = try c.decodeIfPresent([String: String].self, forKey: .picked) ?? [:]
        laid = try c.decodeIfPresent([String: Date].self, forKey: .laid) ?? [:]
        day = try c.decode(String.self, forKey: .day)
        // Saved before each line had its own limit, today's single total says nothing about which Pokémon earned it.
        // Counting it against every line would leave a newly chosen one unable to grow, so each starts the day afresh.
        earnedToday = (try? c.decode([String: Int].self, forKey: .earnedToday)) ?? [:]
        // A line cannot have earned more today than it has at all. An early version of the per-line limit
        // copied the old day's total onto every line, which left a new egg "resting" with no points.
        for (line, n) in earnedToday { earnedToday[line] = min(n, points[line, default: 0]) }
        lastSeen = try c.decode(Date.self, forKey: .lastSeen)
        greeted = try c.decode(String.self, forKey: .greeted)
    }

    /// Someone who chose a grown companion before experience existed keeps it.
    public init(line: String, keepingStage stage: Int, of stages: Int) {
        points[line] = Self.points(forLevel: Self.levels(stages: stages)[max(0, min(stages, stage))])
        agreed[line] = stage
    }

    public static func level(points: Int) -> Int { Int((Double(max(0, points)) / 15).squareRoot()) + 1 }
    public static func points(forLevel l: Int) -> Int { 15 * (l - 1) * (l - 1) }

    /// The level at which each stage appears. Stage 0 is the egg, which hatches at level 2.
    public static func levels(stages: Int) -> [Int] {
        switch stages {
        case ...1: [1, 2]
        case 2: [1, 2, 15]
        default: [1, 2, 10, 20] + (4..<max(4, stages + 1)).map { 20 + ($0 - 3) * 10 }
        }
    }
    public static func stage(level: Int, stages: Int) -> Int { levels(stages: stages).lastIndex { level >= $0 } ?? 0 }

    public func points(_ line: String) -> Int { points[line] ?? 0 }
    public func level(_ line: String) -> Int { Self.level(points: points(line)) }
    /// The stage its level allows, whether or not the person has agreed to it yet. An egg also waits out its incubation.
    public func grownStage(_ line: String, stages: Int, now: Date = Date()) -> Int {
        let s = Self.stage(level: level(line), stages: stages)
        return s > 0 && now < (hatchesAt(line) ?? .distantPast) ? 0 : s
    }
    /// The stage it is at: hatched once its level and time allow, and evolved no further than the person agreed.
    public func stage(_ line: String, stages: Int, now: Date = Date()) -> Int {
        min(grownStage(line, stages: stages, now: now), max(1, agreed[line] ?? 1))
    }
    /// True when it could evolve and is waiting for the person.
    public func isReady(_ line: String, stages: Int, now: Date = Date()) -> Bool {
        grownStage(line, stages: stages, now: now) > stage(line, stages: stages, now: now)
    }
    /// The earliest moment this line's egg can hatch, or nil when time does not hold it back.
    public func hatchesAt(_ line: String) -> Date? { laid[line].map { $0.addingTimeInterval(Self.incubation) } }

    /// A line seen for the first time starts as a new egg, laid now.
    public mutating func pick(_ id: String, for line: String, now: Date = Date()) {
        if picked[line] == nil, points[line] == nil, laid[line] == nil { laid[line] = now }
        picked[line] = id
    }
    /// Every line this person has raised or chosen, most points first.
    public var lines: [String] { Set(points.keys).union(picked.keys).sorted { (points($0), $1) > (points($1), $0) } }

    /// The person agreed to evolve one stage further. Does nothing until the level allows it.
    public mutating func agree(_ line: String, stages: Int) {
        guard isReady(line, stages: stages) else { return }
        agreed[line] = stage(line, stages: stages) + 1
    }

    /// Points still needed for the next level, and the size of the whole step.
    public func toNextLevel(_ line: String) -> (needed: Int, step: Int) {
        let l = level(line), next = Self.points(forLevel: l + 1)
        return (next - points(line), next - Self.points(forLevel: l))
    }
    /// Points this line earned today so far.
    public func earned(_ line: String, on now: Date = Date(), calendar: Calendar = .current) -> Int {
        day == Self.dayKey(now, calendar) ? earnedToday[line, default: 0] : 0
    }
    /// True once this line has earned all of today's points.
    public func isResting(_ line: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        earned(line, on: now, calendar: calendar) >= Self.dailyCap
    }

    /// Points for one hook event that came from a real agent. Returns what was given.
    @discardableResult
    public mutating func record(_ e: [String: Any], for line: String, now: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let id = e["session_id"] as? String, let name = e["hook_event_name"] as? String, !id.hasPrefix("demo-") else { return 0 }
        switch name {
        case "SessionStart":
            let today = Self.dayKey(now, calendar)
            guard greeted != today, now >= lastSeen.addingTimeInterval(-Self.clockSlack) else { return 0 }
            greeted = today
            return earn(Self.firstSessionOfDay, for: line, now: now, calendar: calendar)
        case "UserPromptSubmit":
            started[id] = now
            return 0
        case "Stop":
            guard let begun = started.removeValue(forKey: id) else { return 0 }
            let minutes = min(Self.maxMinutes, max(0, Int(now.timeIntervalSince(begun) / 60)))
            return earn(Self.perTurn + minutes * Self.perMinute, for: line, now: now, calendar: calendar)
        case "StopFailure", "Interrupt", "SessionEnd":
            started[id] = nil
            return 0
        default:
            return 0
        }
    }

    /// The person answered a real request on the pet.
    @discardableResult
    public mutating func answered(for line: String, now: Date = Date(), calendar: Calendar = .current) -> Int {
        earn(Self.perApproval, for: line, now: now, calendar: calendar)
    }

    mutating func earn(_ n: Int, for line: String, now: Date, calendar: Calendar) -> Int {
        guard n > 0, now >= lastSeen.addingTimeInterval(-Self.clockSlack) else { return 0 }
        let today = Self.dayKey(now, calendar)
        if today > day { day = today; earnedToday = [:] }
        lastSeen = max(lastSeen, now)
        let given = max(0, min(n, Self.dailyCap - earnedToday[line, default: 0]))
        earnedToday[line, default: 0] += given
        points[line, default: 0] += given
        return given
    }

    static func dayKey(_ d: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Signs saved progress, so that editing the file by hand is noticed.
public enum Seal {
    struct Envelope: Codable { let body: Data; let mac: Data }

    public static func seal(_ p: Growth, key: SymmetricKey) throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        let body = try e.encode(p)
        return try JSONEncoder().encode(Envelope(body: body, mac: Data(HMAC<SHA256>.authenticationCode(for: body, using: key))))
    }

    /// Nil when the file was changed, is damaged, or was signed with another key.
    public static func open(_ d: Data, key: SymmetricKey) -> Growth? {
        guard let env = try? JSONDecoder().decode(Envelope.self, from: d),
              HMAC<SHA256>.isValidAuthenticationCode(env.mac, authenticating: env.body, using: key) else { return nil }
        return try? JSONDecoder().decode(Growth.self, from: env.body)
    }
}
