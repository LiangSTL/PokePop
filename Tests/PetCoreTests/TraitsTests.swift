import XCTest
@testable import PetCore

final class TraitsTests: XCTestCase {
    func testTablesBecomeWordsAnAgentCanSearch() {
        let t = Traits.parse(
            species: "id,identifier,generation_id,color_id,shape_id,habitat_id,is_baby,is_legendary,is_mythical\n172,pichu,2,10,8,2,1,0,0\n59,arcanine,1,3,8,3,0,0,0",
            pokemon: "id,identifier,species_id,height,weight\n172,pichu,172,3,20\n10229,arcanine-hisui,59,20,1680\n59,arcanine,59,19,1550",
            types: "pokemon_id,type_id,slot\n172,13,1\n59,10,1",
            names: "pokemon_species_id,local_language_id,name,genus\n172,9,Pichu,Tiny Mouse Pokémon\n172,12,皮丘,小鼠宝可梦\n59,9,Arcanine,Legendary Pokémon")
        let pichu = t[172]
        XCTAssertEqual(pichu?.types, ["electric"])
        XCTAssertEqual(pichu?.color, "yellow")
        XCTAssertEqual(pichu?.shape, "quadruped")
        XCTAssertEqual(pichu?.habitat, "forest")
        XCTAssertEqual(pichu?.size, "tiny")
        XCTAssertEqual(pichu?.weightKilograms, 2)
        XCTAssertEqual(pichu?.category, "Tiny Mouse Pokémon")
        XCTAssertEqual(pichu?.names["zh-Hans"], "皮丘")
        XCTAssertEqual(pichu?.baby, true)
        XCTAssertTrue(pichu!.words.isSuperset(of: ["electric", "yellow", "tiny", "mouse", "baby", "forest"]))
        XCTAssertEqual(t[59]?.heightMeters, 1.9, "the species' own form, not a regional one")
        XCTAssertFalse(t[59]!.words.contains("legendary"), "a category name is not rarity")
    }
}
