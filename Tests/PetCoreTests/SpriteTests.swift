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
            let pause = SpriteMotion(mood, elapsed: 1.4)
            XCTAssertEqual(pause.actions.first, "Nod")
            XCTAssertEqual(pause.facing, .front)
            XCTAssertGreaterThan(pause.x, 0)
            XCTAssertEqual(SpriteMotion(mood, elapsed: 3).facing, .left)
            XCTAssertEqual(SpriteMotion(mood, elapsed: 3, still: true).x, 0)
        }
        XCTAssertEqual(SpriteMotion(.working(.running), elapsed: 1.4).actions.first, "Walk")
        XCTAssertEqual(SpriteMotion(.working(.editing), elapsed: 2).actions.prefix(2), ["Attack", "QuickStrike"])
        XCTAssertEqual(Mood.approval.localArt.actions, ["Hop", "Shock"])
        XCTAssertEqual(Mood.asleep.localArt.actions.first, "Sleep")
        XCTAssertEqual(Mood.failed.localArt.actions.first, "Hurt")
    }

    func testThePokemonFacesThePersonAndWalksForwards() {
        // LookUp is drawn from behind in SpriteCollab.
        let moods: [Mood] = [.idle, .working(.thinking), .working(.editing), .working(.running), .working(.searching),
                             .approval, .question, .failed, .celebrating, .done, .asleep]
        for m in moods {
            XCTAssertFalse(m.localArt.actions.contains("LookUp"), "\(m)")
            for t in stride(from: 0.0, to: 12, by: 0.25) { XCTAssertFalse(SpriteMotion(m, elapsed: t).actions.contains("LookUp"), "\(m) at \(t)") }
        }
        // Row 2 of a sheet faces right and row 6 faces left.
        XCTAssertEqual(SpriteMotion.Facing.right.rawValue, 2)
        XCTAssertEqual(SpriteMotion.Facing.left.rawValue, 6)
    }
}
