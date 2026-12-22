import XCTest
@testable import PetCore

final class LineageTests: XCTestCase {
    // A few real lines, in the shape of PokeAPI's pokemon_species.csv.
    let csv = """
    id,identifier,generation_id,evolves_from_species_id
    4,charmander,1,
    5,charmeleon,1,4
    6,charizard,1,5
    25,pikachu,1,172
    26,raichu,1,25
    104,cubone,1,
    105,marowak,1,104
    128,tauros,1,
    133,eevee,1,
    134,vaporeon,1,133
    135,jolteon,1,133
    172,pichu,2,
    """
    var lineage: Lineage { Lineage(csv) }
    let all: Set<Int> = [4, 5, 6, 25, 26, 104, 105, 128, 133, 134, 135, 172]
    func c(_ n: Int, _ variant: String = "") -> Companion { Companion(id: String(format: "%04d", n) + variant, name: "#\(n)", hasSprite: true) }
    func line(_ n: Int, _ variant: String = "") -> Line { Line(for: c(n, variant), lineage: lineage, known: all.contains) }

    func testThreeStages() {
        let l = line(6)
        XCTAssertEqual(l.path, [4, 5, 6])
        XCTAssertEqual(l.stages, 3)
        XCTAssertEqual(l.key, "0004")
        XCTAssertEqual(l.chosenStage, 3)
        XCTAssertEqual(line(4).path, [4, 5, 6], "choosing the first stage still leads on")
    }

    func testTwoStagesAndNone() {
        XCTAssertEqual(line(105).stages, 2)
        XCTAssertEqual(line(105).chosenStage, 2)
        XCTAssertEqual(line(128).stages, 1)
        XCTAssertEqual(line(128).path, [128])
    }

    func testBranches() {
        let eevee = line(133)
        XCTAssertEqual(eevee.path, [133], "it stops where the line splits")
        XCTAssertEqual(eevee.stages, 2)
        XCTAssertEqual(eevee.branches(at: 2, lineage: lineage, known: all.contains), [134, 135])
        XCTAssertEqual(eevee.branches(at: 1, lineage: lineage, known: all.contains), [])
        XCTAssertEqual(line(135).path, [133, 135])
    }

    func testWhatEachStageShows() {
        let l = line(25, "/0001")
        XCTAssertEqual(l.path, [172, 25, 26])
        XCTAssertTrue(l.companion(at: 0).isEgg)
        XCTAssertEqual(l.companion(at: 2).id, "0025/0001", "the chosen form is kept")
        XCTAssertEqual(l.chosenStage, 2)
    }

    func testWithoutTheTableEveryLineHasOneStage() {
        let l = Line(for: c(6), lineage: Lineage(""), known: all.contains)
        XCTAssertEqual(l.path, [6])
        XCTAssertEqual(l.stages, 1)
    }
}
