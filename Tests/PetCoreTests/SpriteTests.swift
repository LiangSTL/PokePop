import XCTest
@testable import PetCore

final class SpriteTests: XCTestCase {
    func testCatalogReadsNestedFormsAndSkipsPlaceholders() throws {
        let data = Data("""
        {
          "0000":{"name":"Template","sprite_files":{"Walk":true},"portrait_files":{},"subgroups":{}},
          "0025":{"name":"Pikachu","sprite_files":{"Idle":false},"portrait_files":{},"subgroups":{
            "0000":{"name":"","sprite_files":{},"portrait_files":{},"subgroups":{
              "0001":{"name":"Shiny","sprite_files":{"Hop":false},"portrait_files":{},"subgroups":{}}}},
            "0002":{"name":"Rock_Star","sprite_files":{},"portrait_files":{"Normal":false},"subgroups":{}},
            "../x":{"name":"Invalid","sprite_files":{"Walk":false},"portrait_files":{},"subgroups":{}}
          }}
        }
        """.utf8)
        let catalog = try Catalog.read(data)
        XCTAssertEqual(catalog.map(\.id), ["0025", "0025/0000/0001"], "an entry with only a portrait is left out")
        XCTAssertEqual(catalog.map(\.name), ["Pikachu", "Pikachu Shiny"])
    }

    func testLocalCatalogIfAvailable() throws {
        guard !Catalog.all.isEmpty else { throw XCTSkip("No local SpriteCollab library") }
        XCTAssertEqual(Set(Catalog.all.map(\.id)).count, Catalog.all.count)
        for c in Catalog.all { XCTAssertEqual(Catalog.companion(c.id), c) }
        if let pikachu = Catalog.companion("0025") {
            XCTAssertEqual(Catalog.companion("25"), pikachu)
            XCTAssertEqual(Catalog.companion("PIKACHU"), pikachu)
            XCTAssertEqual(Catalog.companion("皮卡丘"), pikachu)
            XCTAssertEqual(Catalog.find("pika").first, pikachu)
            XCTAssertEqual(Catalog.find("pikachu", limit: 1), [pikachu])
        }
    }

    private func read(_ xml: String) throws -> [String: SpriteSheet] {
        try SpriteSheet.read(Data("<AnimData><Anims>\(xml)</Anims></AnimData>".utf8))
    }

    private let walk = """
    <Anim><Name>Walk</Name><FrameWidth>32</FrameWidth><FrameHeight>40</FrameHeight>
    <Durations><Duration>6</Duration><Duration>12</Duration></Durations></Anim>
    """

    func testTimingSizesAndCopies() throws {
        let sheets = try read(walk + """
        <Anim><Name>Idle</Name><CopyOf>Hop</CopyOf></Anim>
        <Anim><Name>Hop</Name><CopyOf>Walk</CopyOf></Anim>
        <Anim><Name>Hurt</Name><CopyOf>Pain</CopyOf></Anim>
        <Anim><Name>Pain</Name><CopyOf>Hurt</CopyOf></Anim>
        """)
        let sheet = try XCTUnwrap(sheets["Idle"])
        XCTAssertEqual(sheet.name, "Walk")
        XCTAssertNil(sheets["Hurt"])
        XCTAssertNil(sheets["Pain"])
        XCTAssertTrue(sheet.accepts(width: 64, height: 40))
        XCTAssertTrue(sheet.accepts(width: 64, height: 320))
        XCTAssertFalse(sheet.accepts(width: 64, height: 160))
        XCTAssertFalse(sheet.accepts(width: 32, height: 40))
        XCTAssertEqual([0, 0.09, 0.1, 0.29, 0.30, 0.42, -1, .infinity].map(sheet.column), [0, 0, 1, 1, 0, 1, 0, 0])
    }

    func testInvalidSheetsAreIgnored() throws {
        XCTAssertThrowsError(try SpriteSheet.read(Data("<!DOCTYPE x><x/>".utf8)))
        for (from, to) in [("Walk", "../Walk"), (">6<", ">0<"), (">32<", ">99999<")] {
            XCTAssertTrue(try read(walk.replacingOccurrences(of: from, with: to)).isEmpty)
        }
    }

    func testPacingObservingAndTurning() {
        for activity in [Activity.thinking, .searching] {
            let mood = Mood.working(activity)
            let start = SpriteMotion(mood, elapsed: 0)
            XCTAssertEqual(start.facing, .right)
            XCTAssertEqual(start.x, 0)
            XCTAssertEqual(start.actions.first, "Walk")
            let pause = SpriteMotion(mood, elapsed: activity == .thinking ? 1.6 : 1.0)
            XCTAssertEqual(pause.actions.first, "Idle")
            XCTAssertEqual(pause.facing, .downRight, "it glances aside, still turned towards the person")
            XCTAssertEqual(pause.time, 0, "and holds still while it looks")
            XCTAssertGreaterThan(pause.x, 0)
            XCTAssertEqual(SpriteMotion(mood, elapsed: activity == .thinking ? 3.5 : 2.0).facing, .left)
            XCTAssertEqual(SpriteMotion(mood, elapsed: 3, still: true).x, 0)
        }
        XCTAssertEqual(SpriteMotion(.working(.running), elapsed: 1.4).actions.first, "Walk")
        XCTAssertEqual(SpriteMotion(.working(.editing), elapsed: 2).actions.prefix(2), ["Attack", "QuickStrike"])
        XCTAssertEqual(SpriteMotion(.approval, elapsed: 0).actions, ["Hop"])
        XCTAssertEqual(SpriteMotion(.asleep, elapsed: 25).actions.first, "Sleep")
        XCTAssertEqual(SpriteMotion(.failed, elapsed: 0).actions.first, "Hurt")
        let egg = SpriteMotion(.idle, elapsed: 20, lively: false)
        XCTAssertEqual(egg.x, 0)
        XCTAssertEqual(egg.facing, .front)
        XCTAssertEqual(egg.time, 20)
    }

    private let moods: [Mood] = [.idle, .working(.thinking), .working(.editing), .working(.running), .working(.searching),
                                 .approval, .question, .failed, .celebrating, .done, .asleep]

    func testEveryMoodMixesMovesAndWalksSmoothly() {
        for m in moods {
            let period = SpriteMotion.period(m)
            XCTAssertGreaterThan(period, 1, "\(m)")
            XCTAssertTrue(Choreography.beats(m).allSatisfy { $0.seconds > 0 && !$0.actions.isEmpty }, "\(m)")
            var last = SpriteMotion(m, elapsed: 0).x
            XCTAssertEqual(last, 0, "\(m) starts where it stands")
            for t in stride(from: 0.05, through: period * 2, by: 0.05) {
                let x = SpriteMotion(m, elapsed: t).x
                XCTAssertLessThanOrEqual(abs(x - last), 4, "\(m) jumps at \(t)")
                last = x
            }
            for routine in Choreography.routines(m) { XCTAssertEqual(routine.last { $0.to != nil }?.to ?? 0, 0, "\(m) ends each routine where it began") }
        }
        // The moods someone watches for a while change what they do.
        for m in [Mood.idle, .working(.thinking), .done] {
            let moves = Set(Choreography.beats(m).map { "\($0.actions.first!)-\($0.facing)" })
            XCTAssertGreaterThanOrEqual(moves.count, 3, "\(m)")
        }
    }

    func testTheKindOfMovementTellsTheState() {
        let bounces = ["Hop", "Shock", "Pose", "Appeal"]
        for m in [Mood.working(.thinking), .working(.searching), .working(.running), .working(.editing)] {
            for beat in Choreography.beats(m) { XCTAssertFalse(bounces.contains(beat.actions[0]), "busy \(m) bounces with \(beat.actions)") }
        }
        for m in [Mood.approval, .question] {
            XCTAssertTrue(Choreography.beats(m).allSatisfy { $0.facing == .front && $0.to == nil }, "\(m) stays facing the person")
            XCTAssertTrue(Choreography.beats(m).contains { $0.actions[0] == "Hop" }, "\(m) bounces to ask")
        }
        let hopping = { (m: Mood) in
            Choreography.beats(m).filter { $0.actions[0] == "Hop" }.reduce(0) { $0 + $1.seconds } / SpriteMotion.period(m)
        }
        XCTAssertGreaterThan(hopping(.approval), hopping(.question) * 2, "an approval is the loudest")
    }

    func testWaitingForAnAnswerDoesNotNod() {
        for t in stride(from: 0.0, to: SpriteMotion.period(.question), by: 0.1) {
            XCTAssertFalse(SpriteMotion(.question, elapsed: t).actions.contains("Nod"), "at \(t)")
            XCTAssertEqual(SpriteMotion(.question, elapsed: t).x, 0)
        }
    }

    func testThePokemonFacesThePersonAndWalksForwards() {
        // LookUp, Sit, Rotate and Twirl show its back in SpriteCollab.
        XCTAssertTrue(Choreography.unseen.isSuperset(of: ["LookUp", "Sit", "Rotate", "Twirl"]))
        for m in moods {
            XCTAssertTrue(Choreography.unseen.isDisjoint(with: m.localArt.actions), "\(m)")
            for beat in Choreography.beats(m) { XCTAssertTrue(Choreography.unseen.isDisjoint(with: beat.actions), "\(m) uses \(beat.actions)") }
        }
        // Row 2 of a sheet faces right and row 6 faces left.
        XCTAssertEqual(SpriteMotion.Facing.right.rawValue, 2)
        XCTAssertEqual(SpriteMotion.Facing.left.rawValue, 6)
        XCTAssertEqual(SpriteMotion.Facing.downRight.rawValue, 1)
        XCTAssertEqual(SpriteMotion.Facing.downLeft.rawValue, 7)
    }
}
