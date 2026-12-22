import XCTest
@testable import PetCore

final class ChatTitleTests: XCTestCase {
    func testTheLastTitleTheAppWroteIsTheName() {
        let lines = [
            #"{"type":"agent-name","agentName":"Desktop pet","sessionId":"a"}"#,
            #"{"type":"user","message":{"content":"custom-title is just a word here"}}"#,
            #"{"type":"custom-title","customTitle":"做一个天气小程序","sessionId":"a"}"#,
            #"{"type":"agent-name","agentName":"Something else","sessionId":"a"}"#,
            "not json",
        ].joined(separator: "\n")
        XCTAssertEqual(ChatTitle.parse(Data(lines.utf8)), "做一个天气小程序", "a title the person set wins")
        XCTAssertEqual(ChatTitle.parse(Data(#"{"type":"agent-name","agentName":"  Tidy the desktop \n"}"#.utf8)), "Tidy the desktop")
        XCTAssertNil(ChatTitle.parse(Data(#"{"type":"user"}"#.utf8)))
    }

    func testOnlyTranscriptsAreRead() {
        XCTAssertNil(ChatTitle.load("/etc/hosts"))
        XCTAssertNil(ChatTitle.load(NSHomeDirectory() + "/.ssh/id_ed25519"))
    }

    func testThePetStateUsesTheTitle() {
        var s = PetState()
        _ = s.apply(["hook_event_name": "UserPromptSubmit", "session_id": "a", "cwd": "/x/garden-planner", "session_title": "整理花园", "prompt": "hi"])
        XCTAssertEqual(s.ordered.first?.project, "整理花园")
        _ = s.apply(["hook_event_name": "Stop", "session_id": "b", "cwd": "/x/garden-planner"])
        XCTAssertEqual(s.ordered.first { $0.id == "b" }?.project, "garden-planner", "without a title, the folder")
    }
}
