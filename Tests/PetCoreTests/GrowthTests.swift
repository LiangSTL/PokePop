import XCTest
import CryptoKit
@testable import PetCore

final class GrowthTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func ev(_ n: String, _ s: String = "a") -> [String: Any] { ["hook_event_name": n, "session_id": s] }

    /// Runs one turn of `minutes` starting at `at`, and returns the points it gave.
    func turn(_ p: inout Growth, at: Date, minutes: Double, session: String = "a") -> Int {
        p.record(ev("UserPromptSubmit", session), for: "L", now: at, calendar: utc)
        return p.record(ev("Stop", session), for: "L", now: at.addingTimeInterval(minutes * 60), calendar: utc)
    }

    func testAFinishedTurnEarnsBasePlusMinutes() {
        var p = Growth()
        XCTAssertEqual(turn(&p, at: t0, minutes: 7.5), 17)
        XCTAssertEqual(turn(&p, at: t0.addingTimeInterval(600), minutes: 120), 40, "minutes are capped per turn")
        XCTAssertEqual(p.points("L"), 57)
        XCTAssertEqual(p.points("M"), 0)
    }

    func testOnlyRealTurnsCount() {
        var p = Growth()
        XCTAssertEqual(p.record(ev("Stop"), for: "L", now: t0, calendar: utc), 0, "a Stop without a turn earns nothing")
        p.record(ev("UserPromptSubmit"), for: "L", now: t0, calendar: utc)
        p.record(ev("StopFailure"), for: "L", now: t0, calendar: utc)
        XCTAssertEqual(p.record(ev("Stop"), for: "L", now: t0, calendar: utc), 0, "a failed turn earns nothing")
        XCTAssertEqual(turn(&p, at: t0, minutes: 5, session: "demo-A"), 0, "the demo earns nothing")
    }

    func testFirstSessionOfTheDay() {
        var p = Growth()
        XCTAssertEqual(p.record(ev("SessionStart", "a"), for: "L", now: t0, calendar: utc), 5)
        XCTAssertEqual(p.record(ev("SessionStart", "b"), for: "L", now: t0.addingTimeInterval(60), calendar: utc), 0)
        XCTAssertEqual(p.record(ev("SessionStart", "c"), for: "L", now: t0.addingTimeInterval(86_400), calendar: utc), 5)
    }

    func testADayHasACap() {
        var p = Growth()
        var at = t0
        for _ in 0..<20 { turn(&p, at: at, minutes: 30); at += 1800 }
        XCTAssertEqual(p.earned("L", on: at, calendar: utc), Growth.dailyCap)
        XCTAssertEqual(p.points("L"), Growth.dailyCap)
        XCTAssertTrue(p.isResting("L", now: at, calendar: utc))
        XCTAssertEqual(p.answered(for: "L", now: at, calendar: utc), 0)
        XCTAssertGreaterThan(turn(&p, at: t0.addingTimeInterval(2 * 86_400), minutes: 1), 0, "a new day starts again")
    }

    func testEachPokemonHasItsOwnDailyLimit() {
        var p = Growth()
        var at = t0
        for _ in 0..<20 { turn(&p, at: at, minutes: 30); at += 1800 }
        XCTAssertEqual(p.answered(for: "L", now: at, calendar: utc), 0, "this one is full for today")
        XCTAssertEqual(p.answered(for: "M", now: at, calendar: utc), Growth.perApproval, "a Pokémon chosen later the same day still grows")
        XCTAssertFalse(p.isResting("M", now: at, calendar: utc))
    }

    func testMovingTheClockGainsNothing() {
        var p = Growth()
        turn(&p, at: t0, minutes: 1)
        // Forward a day, earn, then set the clock back to the real time.
        turn(&p, at: t0.addingTimeInterval(86_400), minutes: 1)
        let before = p.points("L")
        XCTAssertEqual(turn(&p, at: t0.addingTimeInterval(3600), minutes: 1), 0, "earned nothing while the clock is behind")
        XCTAssertEqual(p.points("L"), before)
        XCTAssertGreaterThan(turn(&p, at: t0.addingTimeInterval(86_400 + 60), minutes: 1), 0, "earns again once time catches up")
    }

    /// An ordinary day: ten turns of six minutes, about an hour of agent work.
    func day(_ p: inout Growth, _ d: Int) {
        for i in 0..<10 { turn(&p, at: t0.addingTimeInterval(Double(d) * 86_400 + Double(i) * 900), minutes: 6) }
    }

    func testLevelsAndStages() {
        XCTAssertEqual(Growth.level(points: 0), 1)
        XCTAssertEqual(Growth.level(points: Growth.points(forLevel: 10) - 1), 9)
        XCTAssertEqual(Growth.level(points: Growth.points(forLevel: 10)), 10)
        XCTAssertEqual(Growth.levels(stages: 1), [1, 2])
        XCTAssertEqual(Growth.levels(stages: 2), [1, 2, 15])
        XCTAssertEqual(Growth.levels(stages: 3), [1, 2, 10, 20])

        var p = Growth()
        XCTAssertEqual(p.stage("L", stages: 3), 0, "everything starts as an egg")
        var days = 0
        day(&p, 0)
        XCTAssertEqual(p.stage("L", stages: 3), 1, "the egg hatches on the first day, without asking")
        while p.level("L") < 10 { days += 1; day(&p, days) }
        XCTAssertEqual(p.grownStage("L", stages: 3), 2)
        XCTAssertTrue((5...9).contains(days), "the second stage takes about a week, took \(days) days")
        while p.level("L") < 20 { days += 1; day(&p, days) }
        XCTAssertEqual(p.grownStage("L", stages: 3), 3)
        XCTAssertEqual(p.grownStage("L", stages: 2), 2, "a two-stage line evolves at level 15")
        XCTAssertTrue((28...38).contains(days), "the last stage takes about a month, took \(days) days")
    }

    func testANewEggNeedsTenMinutesAndALevel() {
        var p = Growth()
        p.pick("0172", for: "L", now: t0)
        _ = turn(&p, at: t0, minutes: 5)
        XCTAssertGreaterThanOrEqual(p.level("L"), 2)
        XCTAssertEqual(p.stage("L", stages: 3, now: t0.addingTimeInterval(9 * 60)), 0, "level 2 alone is not enough")
        XCTAssertEqual(p.stage("L", stages: 3, now: t0.addingTimeInterval(10 * 60)), 1, "hatches once ten minutes have passed")

        var q = Growth()
        q.pick("0133", for: "0133", now: t0)
        XCTAssertEqual(q.stage("0133", stages: 2, now: t0.addingTimeInterval(3600)), 0, "time alone is not enough")
        q.pick("0134", for: "0133", now: t0.addingTimeInterval(3600))
        XCTAssertEqual(q.hatchesAt("0133"), t0.addingTimeInterval(10 * 60), "choosing it again does not lay a new egg")
    }

    func testEvolvingWaitsForAYes() {
        var p = Growth()
        var days = 0
        while p.level("L") < 20 { day(&p, days); days += 1 }
        XCTAssertEqual(p.stage("L", stages: 3), 1, "level alone does not evolve it")
        XCTAssertTrue(p.isReady("L", stages: 3))
        p.agree("L", stages: 3)
        XCTAssertEqual(p.stage("L", stages: 3), 2, "one yes is one stage")
        p.agree("L", stages: 3)
        XCTAssertEqual(p.stage("L", stages: 3), 3)
        XCTAssertFalse(p.isReady("L", stages: 3))
        p.agree("L", stages: 3)
        XCTAssertEqual(p.stage("L", stages: 3), 3, "nothing past the last stage")

        var q = Growth()
        q.agree("L", stages: 3)
        XCTAssertEqual(q.stage("L", stages: 3), 0, "agreeing early does nothing")
    }

    func testEveryLineIsRemembered() {
        var p = Growth()
        p.pick("0134", for: "0133")
        turn(&p, at: t0, minutes: 3)
        p.pick("0025/0001", for: "L")
        XCTAssertEqual(p.lines, ["L", "0133"], "most points first")
        XCTAssertEqual(p.picked["0133"], "0134")
    }

    func testEarlierChoicesAreKept() throws {
        let p = Growth(line: "L", keepingStage: 3, of: 3)
        XCTAssertEqual(p.level("L"), 20)
        XCTAssertEqual(p.stage("L", stages: 3), 3)
        XCTAssertEqual(p.stage("M", stages: 3), 0)
        // Progress saved before agreeing existed still opens.
        let old = Data(#"{"points":{"L":200},"stay":{},"day":"2026-12-21","earnedToday":5,"lastSeen":0,"greeted":""}"#.utf8)
        let opened = try JSONDecoder().decode(Growth.self, from: old)
        XCTAssertEqual(opened.points("L"), 200)
        // A single total from before each line had its own limit is not held against any one Pokémon.
        XCTAssertEqual(opened.earned("L", on: ISO8601DateFormatter().date(from: "2026-12-21T12:00:00Z")!, calendar: utc), 0)
    }

    func testEditedFilesAreRejected() throws {
        let key = SymmetricKey(size: .bits256)
        var p = Growth()
        turn(&p, at: t0, minutes: 3)
        let saved = try Seal.seal(p, key: key)
        XCTAssertEqual(Seal.open(saved, key: key)?.points("L"), 13)
        XCTAssertNil(Seal.open(saved, key: SymmetricKey(size: .bits256)), "another key")
        XCTAssertNil(Seal.open(Data("{}".utf8), key: key))

        // Rewrite the points inside the envelope, keeping the old signature.
        var env = try JSONSerialization.jsonObject(with: saved) as! [String: Any]
        let body = String(decoding: Data(base64Encoded: env["body"] as! String)!, as: UTF8.self).replacingOccurrences(of: "13", with: "9999")
        env["body"] = Data(body.utf8).base64EncodedString()
        XCTAssertNil(Seal.open(try JSONSerialization.data(withJSONObject: env), key: key))
    }

    func testADailyCountLargerThanTheLinesPointsIsCorrected() throws {
        let saved = Data(#"{"points":{"egg":0,"old":300},"day":"2026-12-22","earnedToday":{"egg":300,"old":300},"lastSeen":0,"greeted":""}"#.utf8)
        let g = try JSONDecoder().decode(Growth.self, from: saved)
        let noon = ISO8601DateFormatter().date(from: "2026-12-22T12:00:00Z")!
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(g.earned("egg", on: noon, calendar: utc), 0)
        XCTAssertEqual(g.earned("old", on: noon, calendar: utc), 300)
        XCTAssertEqual(g.points("egg"), 0)
    }
}
