import XCTest
@testable import PetCore

final class PetStateTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func ev(_ n: String, _ s: String = "a", _ x: [String: Any] = [:]) -> [String: Any] {
        ["hook_event_name": n, "session_id": s, "cwd": "/x/\(s)"].merging(x) { $1 }
    }

    func testCursorEventsAreUnderstood() {
        var p = PetState(now: t0)
        let base: [String: Any] = ["conversation_id": "c1", "cursor_version": "3.34", "workspace_roots": ["/w/shop"]]
        p.apply(base.merging(["hook_event_name": "beforeSubmitPrompt", "prompt": "hi"]) { $1 }, now: t0)
        XCTAssertEqual(p.sessions["c1"]?.project, "shop")
        p.apply(base.merging(["hook_event_name": "preToolUse", "tool_name": "Shell", "tool_input": ["command": "ls"]]) { $1 }, now: t0)
        XCTAssertEqual(p.sessions["c1"]?.status, .working(.running))
        p.apply(base.merging(["hook_event_name": "stop", "status": "error"]) { $1 }, now: t0)
        XCTAssertEqual(p.sessions["c1"]?.status, .failed)
        p.apply(base.merging(["hook_event_name": "sessionEnd"]) { $1 }, now: t0)
        XCTAssertNil(p.sessions["c1"])
    }

    func testTheAgentIsRemembered() {
        var p = PetState(now: t0)
        p.apply(ev("UserPromptSubmit", "a", [AgentApp.key: "codex"]), now: t0)
        p.apply(ev("PreToolUse", "a", ["tool_name": "apply_patch"]), now: t0)
        XCTAssertEqual(p.sessions["a"]?.status, .working(.editing))
        let a = p.apply(ev("PermissionRequest", "a", ["tool_name": "Bash", "tool_input": ["command": "ls"]]), now: t0)
        XCTAssertEqual(a?.app, .codex, "the card offers to open the app the request came from")
        p.apply(ev("UserPromptSubmit", "b"), now: t0)
        XCTAssertEqual(p.sessions["b"]?.app, .claude, "an event no agent vouched for counts as Claude Code")
    }

    func testApprovalOutranksOtherSessions() {
        var p = PetState(now: t0)
        p.apply(ev("UserPromptSubmit", "a"), now: t0)
        p.apply(ev("StopFailure", "b"), now: t0)
        XCTAssertEqual(p.mood(now: t0), .failed)
        let a = p.apply(ev("PermissionRequest", "a", ["tool_name": "Bash", "tool_input": ["command": "ls"]]), now: t0)
        XCTAssertEqual(a?.detail, "ls")
        XCTAssertEqual(p.mood(now: t0), .approval)
        p.resolve(a!.id, .allowed, now: t0)
        XCTAssertEqual(p.mood(now: t0), .failed)
        p.markSeen("b")
        XCTAssertEqual(p.mood(now: t0), .working(.thinking))
    }

    func testParallelToolDoesNotHideOpenApproval() {
        var p = PetState(now: t0)
        p.apply(ev("UserPromptSubmit"), now: t0)
        p.apply(ev("PermissionRequest", "a", ["tool_name": "Bash"]), now: t0)
        p.apply(ev("PostToolUse", "a", ["tool_name": "Read"]), now: t0)
        XCTAssertEqual(p.mood(now: t0), .approval)
        XCTAssertEqual(p.sessions["a"]?.status, .approval)
        p.apply(ev("Interrupt"), now: t0)
        XCTAssertTrue(p.approvals.isEmpty)
        XCTAssertEqual(p.mood(now: t0), .idle)
    }

    func testQuestionsAreNeverApprovable() {
        var p = PetState(now: t0)
        XCTAssertNil(p.apply(ev("PermissionRequest", "a", ["tool_name": "AskUserQuestion"]), now: t0))
        XCTAssertEqual(p.mood(now: t0), .question)
    }

    func testCelebrateThenDoneThenSleepAfterSeen() {
        var p = PetState(now: t0)
        p.apply(ev("Stop"), now: t0)
        XCTAssertEqual(p.mood(now: t0), .celebrating)
        XCTAssertEqual(p.mood(now: t0 + 10), .done)
        p.markSeen("a")
        XCTAssertEqual(p.mood(now: t0 + 10), .idle)
        XCTAssertEqual(p.mood(now: t0 + 400), .asleep)
    }

    func testLateHelperDoesNotReviveFinishedTurn() {
        var p = PetState(now: t0)
        p.apply(ev("UserPromptSubmit"), now: t0)
        p.apply(ev("SubagentStart", "a", ["agent_id": "h"]), now: t0)
        XCTAssertEqual(p.helperCount(now: t0), 1)
        p.apply(ev("Stop"), now: t0)
        p.apply(ev("PreToolUse", "a", ["tool_name": "Bash", "agent_id": "h"]), now: t0 + 10)
        XCTAssertEqual(p.mood(now: t0 + 10), .done)
        p.apply(ev("SubagentStop", "a", ["agent_id": "h"]), now: t0)
        XCTAssertEqual(p.helperCount(now: t0), 0)
    }

    func testAnsweringInClaudeRemovesTheCard() {
        var p = PetState(now: t0)
        let ask: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "ls"]]
        p.apply(ev("UserPromptSubmit"), now: t0)
        p.apply(ev("PermissionRequest", "a", ask), now: t0)
        p.apply(ev("PostToolUse", "a", ask), now: t0)
        XCTAssertEqual(p.mood(now: t0), .working(.thinking))
        p.apply(ev("PermissionRequest", "a", ask), now: t0)
        p.apply(ev("PostToolBatch", "a", ["agent_id": "other"]), now: t0)
        XCTAssertEqual(p.mood(now: t0), .approval)
        p.apply(ev("PostToolBatch"), now: t0)
        XCTAssertTrue(p.approvals.isEmpty)
    }

    func testRequestIsShownInFull() {
        let d = PetState.detail(["command": "ls\u{202e}x", "dangerouslyDisableSandbox": true])
        XCTAssertTrue(d.hasPrefix("ls\\u{202e}x"))
        XCTAssertTrue(d.hasSuffix("dangerouslyDisableSandbox: true"))
        XCTAssertEqual(PetState.detail([:]), "(No details)")
    }

    func testTimedOutRequestStillNeedsAnAnswer() {
        var p = PetState(now: t0)
        p.apply(ev("UserPromptSubmit"), now: t0)
        let a = p.apply(ev("PermissionRequest", "a", ["tool_name": "Bash"]), now: t0)!
        p.resolve(a.id, .withdrawn, now: t0 + 590)
        XCTAssertEqual(p.mood(now: t0 + 590), .question)
    }

    func testBackgroundHelperApprovalDoesNotRestartTurn() {
        var p = PetState(now: t0)
        p.apply(ev("Stop"), now: t0)
        let a = p.apply(ev("PermissionRequest", "a", ["tool_name": "Bash", "agent_id": "h"]), now: t0)!
        p.resolve(a.id, .allowed, now: t0)
        XCTAssertEqual(p.mood(now: t0), .idle)
        p.forgetOld(now: t0 + 13 * 3600)
        XCTAssertTrue(p.sessions.isEmpty)
    }

    func testPlacementStaysOnScreen() {
        let s = CGRect(x: 0, y: 0, width: 1400, height: 900)
        let top = Placement.fit(origin: CGPoint(x: 9999, y: 9999), cardBelow: false, screen: s)
        XCTAssertTrue(top.cardBelow)
        let again = Placement.fit(origin: top.origin, cardBelow: true, screen: s)
        XCTAssertEqual(again.origin, top.origin)
        XCTAssertFalse(Placement.fit(origin: .zero, cardBelow: false, screen: s).cardBelow)
    }

    func testStaleWorkStopsCountingAndEndRemoves() {
        var p = PetState(now: t0)
        p.apply(ev("PreToolUse", "a", ["tool_name": "Edit"]), now: t0)
        XCTAssertEqual(p.mood(now: t0 + 60), .working(.editing))
        XCTAssertEqual(p.mood(now: t0 + 1801), .asleep)
        p.apply(ev("SessionEnd"), now: t0)
        XCTAssertTrue(p.sessions.isEmpty)
    }

    func testCursorAsksBeforeCommandsAndTools() {
        var p = PetState(now: t0)
        let base: [String: Any] = ["conversation_id": "c2", "cursor_version": "3.34", "workspace_roots": ["/w/shop"]]
        let a = p.apply(base.merging(["hook_event_name": "beforeShellExecution", "command": "rm -rf build", "cwd": "/w/shop"]) { $1 }, now: t0)
        XCTAssertEqual(a?.tool, "Bash")
        XCTAssertEqual(a?.detail, "rm -rf build")
        XCTAssertEqual(a?.app, .cursor)
        let m = p.apply(base.merging(["hook_event_name": "beforeMCPExecution", "tool_name": "send_email",
                                      "tool_input": "{\"to\":\"a@b.c\"}", "url": "https://mail.example"]) { $1 }, now: t0)
        XCTAssertEqual(m?.tool, "MCP: send_email")
        XCTAssertTrue(m?.detail.contains("to: a@b.c") == true)
        XCTAssertTrue(m?.detail.contains("server: https://mail.example") == true)
        func json(_ d: Data) -> [String: String] { (try? JSONSerialization.jsonObject(with: d) as? [String: String]) ?? [:] }
        XCTAssertEqual(json(PetState.reply(.allowed, app: .cursor))["permission"], "allow")
        XCTAssertEqual(json(PetState.reply(.denied, app: .cursor))["permission"], "deny")
        XCTAssertEqual(json(PetState.reply(.deferred, app: .cursor))["permission"], "ask")
        XCTAssertTrue(PetState.reply(.withdrawn, app: .cursor).isEmpty)
        XCTAssertTrue(String(decoding: PetState.reply(.allowed, app: .codex), as: UTF8.self).contains("hookSpecificOutput"))
    }

    func testTheTaskIsTheFirstLineOfThePrompt() {
        var p = PetState(now: t0)
        p.apply(["hook_event_name": "UserPromptSubmit", "session_id": "s9", "cwd": "/w/a", "prompt": "\n  Fix   the login\tbug\nand add a test"], now: t0)
        XCTAssertEqual(p.sessions["s9"]?.task, "Fix the login bug")
        p.apply(["hook_event_name": "UserPromptSubmit", "session_id": "s9", "cwd": "/w/a", "prompt": String(repeating: "a", count: 200)], now: t0)
        XCTAssertEqual(p.sessions["s9"]?.task?.count, 90)
    }

    func testAgentMadeTurnsKeepThePersonsTask() {
        var p = PetState(now: t0)
        p.apply(["hook_event_name": "UserPromptSubmit", "session_id": "s8", "cwd": "/w/a", "prompt": "Ship the release"], now: t0)
        p.apply(["hook_event_name": "UserPromptSubmit", "session_id": "s8", "cwd": "/w/a", "prompt": "<task-notification>\n<task-id>x</task-id>"], now: t0)
        XCTAssertEqual(p.sessions["s8"]?.task, "Ship the release")
    }

    func testRelayAgentsShowWhatTheyDo() {
        var p = PetState(now: t0)
        p.report(.muse, .working, task: "Plan the\nTokyo trip", now: t0)
        let id = "relay:muse"
        XCTAssertEqual(p.sessions[id]?.app, .muse)
        XCTAssertEqual(p.sessions[id]?.project, "Muse")
        XCTAssertEqual(p.sessions[id]?.task, "Plan the", "only the first line is shown")
        XCTAssertEqual(p.mood(now: t0), .working(.thinking))
        p.report(.muse, .needsYou, task: "Pick a hotel", now: t0.addingTimeInterval(5))
        XCTAssertEqual(p.mood(now: t0.addingTimeInterval(5)), .question)
        XCTAssertTrue(p.approvals.isEmpty, "a relay agent can never ask for an approval on the pet")
        p.markAllSeen()
        XCTAssertEqual(p.sessions[id]?.status, .question, "opening the list does not answer it")
        p.markSeen(id)
        XCTAssertEqual(p.sessions[id]?.status, .idle, "opening the agent does")
        p.report(.grokbot, .done, task: nil, now: t0.addingTimeInterval(9))
        XCTAssertEqual(p.sessions["relay:grokbot"]?.status, .done)
        XCTAssertEqual(AgentApp(relayName: "something-else"), .other)
        XCTAssertEqual(AgentApp(relayName: "claude"), .claude)
    }

    func testATurnThatEndsWithAQuestionWaitsForAnAnswer() {
        var s = PetState()
        let base: [String: Any] = ["session_id": "q", "cwd": "/w/garden-planner", Session.hostKey: "local_1234-abcd"]
        s.apply(base.merging(["hook_event_name": "UserPromptSubmit", "prompt": "<!-- reply 3 -->\nplan the beds"]) { $1 })
        XCTAssertEqual(s.sessions["q"]?.task, "plan the beds")
        XCTAssertEqual(s.sessions["q"]?.hostID, "local_1234-abcd")
        s.apply(base.merging(["hook_event_name": "PreToolUse", "tool_name": "mcp__ccd_turn__wrap_up",
                              "tool_input": ["recap": "Two layouts drawn.", "ask": "Which layout?"]]) { $1 })
        s.apply(base.merging(["hook_event_name": "Stop"]) { $1 })
        XCTAssertEqual(s.sessions["q"]?.status, .question)
        // A question mark alone is not a question for the person, and a new turn starts fresh.
        s.apply(base.merging(["hook_event_name": "UserPromptSubmit", "prompt": "the first"]) { $1 })
        s.apply(base.merging(["hook_event_name": "PreToolUse", "tool_name": "mcp__ccd_turn__wrap_up",
                              "tool_input": ["recap": "Planted. Why tulips? They were on sale."]]) { $1 })
        s.apply(base.merging(["hook_event_name": "Stop", "last_assistant_message": "Want more?"]) { $1 })
        XCTAssertEqual(s.sessions["q"]?.status, .done)
    }

    func testOnlyTheClaudeAppsOwnSessionNamesAreKept() {
        var s = PetState()
        s.apply(["session_id": "x", "cwd": "/w", "hook_event_name": "Stop", Session.hostKey: "claude://evil"])
        XCTAssertNil(s.sessions["x"]?.hostID)
    }
}
