import XCTest
@testable import PetCore

final class PopPathsTests: XCTestCase {
    func testOverrides() {
        XCTAssertEqual(PopPaths.override("SOCKET", environment: ["AGENTPET_SOCKET": "old"]), "old")
        XCTAssertEqual(PopPaths.override("SOCKET", environment: ["AGENTPET_SOCKET": "old", "POKEPOP_SOCKET": "new"]), "new")
        XCTAssertNil(PopPaths.override("SOCKET", environment: ["POKEPOP_SOCKET": ""]))
    }

    func testHomeSelection() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let new = dir.appendingPathComponent(".pokepop"), old = dir.appendingPathComponent(".agentpet")
        defer { try? fm.removeItem(at: dir) }
        XCTAssertEqual(PopPaths.dataDirectory(current: new, legacy: old), new)
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        XCTAssertEqual(PopPaths.dataDirectory(current: new, legacy: old), old)
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        XCTAssertEqual(PopPaths.dataDirectory(current: new, legacy: old), new)
    }

    func testSelfTestCannotUseProductionSocket() {
        for name in [".agentpet", ".pokepop"] {
            XCTAssertFalse(PopPaths.isTestSocket(NSHomeDirectory() + "/" + name + "/pet.sock"))
        }
        XCTAssertTrue(PopPaths.isTestSocket("/tmp/pokepop-test.sock"))
    }
}
