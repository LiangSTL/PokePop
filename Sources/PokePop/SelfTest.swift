#if DEBUG
import AppKit
import SwiftUI
import PetCore

/// Clicks and drags the real window from inside the app. Set POKEPOP_SOCKET to a spare path first.
@MainActor func selfTest(_ d: AppDelegate, out: String) async {
    var failed = false
    d.savesPosition = false
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failed = true } }
    func picture(_ name: String, window: NSWindow? = nil) {
        guard let v = (window ?? d.panel).contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r)
        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }
    func event(_ t: NSEvent.EventType, _ p: NSPoint, clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: d.panel.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }
    func mouse(_ t: NSEvent.EventType, _ p: NSPoint) { d.panel.sendEvent(event(t, p)) }
    func click(_ p: NSPoint) async { mouse(.leftMouseDown, p); await wait(0.05); mouse(.leftMouseUp, p); await wait(0.3) }
    /// Goes through the app's event queue, as a real double-click does, so the view can read its click count.
    func doubleClick(_ p: NSPoint) async {
        for n in 1...2 {
            NSApp.postEvent(event(.leftMouseDown, p, clicks: n), atStart: false); await wait(0.05)
            NSApp.postEvent(event(.leftMouseUp, p, clicks: n), atStart: false); await wait(0.1)
        }
        await wait(0.2)
    }
    func ask(_ command: String, timeout: Int = 12) -> (Process, Pipe) {
        let p = Process(), o = Pipe()
        let body = try! JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "session_id": "t", "cwd": "/w/api-server", "tool_name": "Bash", "tool_input": ["command": command, "dangerouslyDisableSandbox": true]])
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl"); p.standardOutput = o
        p.arguments = ["-s", "--max-time", String(timeout), "--unix-socket", socketPath, "-d", String(decoding: body, as: UTF8.self), "http://pet/event"]
        try! p.run(); return (p, o)
    }
    func answer(_ x: (Process, Pipe)) async -> String {
        for _ in 0..<20 where x.0.isRunning { await wait(0.1) }
        if x.0.isRunning { x.0.terminate(); return "(no answer)" }
        return String(decoding: x.1.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
    await wait(1)
    Cry.enabled = false // the app turns cries on as it starts; the self-test stays silent
    // Drawn first: it needs nothing from the steps below.
    var cloud = PetState()
    cloud.report(.muse, .working, task: "Plan the Tokyo trip")
    cloud.report(.grokbot, .needsYou, task: "Pick between two hotels")
    cloud.report(.chatgpt, .done, task: "Summarise the quarterly report")
    cloud.report(.openclaw, .working, task: "Sort this week's receipts")
    cloud.report(.hermes, .failed, task: "Book the dentist")
    cloud.apply(["session_id": "a", "cwd": "/w/weather-app", AgentApp.key: "claude", "hook_event_name": "UserPromptSubmit", "prompt": "Add a five-day forecast"])
    write(Card(width: 284, speaker: "Lv. \(d.model.level)") {
              VStack(spacing: 4) { ForEach(cloud.ordered) { SessionRow(session: $0) } }
          }
            .padding(24).background(Color(red: 0.91, green: 0.96, blue: 1)).environment(\.colorScheme, .light),
          to: out + "/cloud.png")
    let screen = NSScreen.main!.visibleFrame, body = NSPoint(x: 192, y: 60)
    // The card sits lower when the companion is small.
    let drop = max(0, CreatureView.height - CreatureView.top(of: d.model.companion) - 14)
    // Aim at the centers of the 96- and 62-point choices, including the gap.
    let allow = NSPoint(x: 90, y: 224 - drop), deny = NSPoint(x: 174, y: 224 - drop)
    func drag(to origin: NSPoint, from p: NSPoint) async {
        let a = d.panel.frame.origin
        d.pointer = { NSPoint(x: a.x + p.x, y: a.y + p.y) }
        mouse(.leftMouseDown, p); await wait(0.05)
        mouse(.leftMouseDragged, NSPoint(x: p.x + 10, y: p.y + 10)); await wait(0.05)
        d.pointer = { NSPoint(x: origin.x + p.x, y: origin.y + p.y) }
        mouse(.leftMouseDragged, NSPoint(x: p.x + 20, y: p.y + 20)); await wait(0.05)
        mouse(.leftMouseUp, NSPoint(x: p.x + 20, y: p.y + 20)); await wait(0.3)
    }
    let start = NSPoint(x: screen.midX, y: screen.minY + 40)
    // Target the same pet position even when the saved window starts with its card below.
    let shift = d.model.cardBelow ? PetView.size.height - 200 : 0
    await drag(to: NSPoint(x: start.x, y: start.y - shift), from: NSPoint(x: body.x, y: body.y + shift))
    check(hypot(d.panel.frame.minX - start.x, d.panel.frame.minY - start.y) < 2, "dragging moves the companion")
    check(!d.model.listOpen, "dragging does not open the list")
    await click(body); check(d.model.listOpen, "a click opens the list"); picture("list")
    await click(body); check(!d.model.listOpen, "a second click closes it")
    await doubleClick(body)
    check(!d.model.listOpen && d.model.cheerUntil > Date(), "a double-click makes it hop and leaves the list closed")
    await wait(1.2)

    var q = ask("npm run build"); await wait(0.35)
    check(d.model.state.approvals.count == 1, "a request shows a card")
    await click(allow); check(d.model.state.approvals.count == 1, "a click in the first moment is ignored")
    await wait(0.8); picture("approval")
    if let request = d.model.state.approvals.first {
        let frames = LazyVGrid(columns: [.init(.fixed(300), spacing: 24), .init(.fixed(300))], spacing: 36) {
            ForEach(DialogueSkin.allCases, id: \.self) { skin in
                ApprovalCard(approval: request, more: 0, frozen: true) { _ in }
                    .environment(\.dialogueSkin, skin)
                    .environment(\.cardAbovePet, false)
            }
        }
        .frame(width: 624).padding(24).background(Color(red: 0.91, green: 0.96, blue: 1))
        write(frames, to: out + "/requests.png")
    }
    await click(allow)
    var r = await answer(q); check(r.contains("\"allow\""), "Allow once answers allow")
    q = ask("rm -rf build")
    for _ in 0..<30 where d.model.state.approvals.isEmpty { await wait(0.1) }
    check(d.model.state.approvals.first?.detail.contains("rm -rf build") == true, "the second request is visible")
    await wait(1.3); await click(deny)
    r = await answer(q); check(r.contains("\"deny\""), "Deny answers deny")
    let long = (1...25).map { "echo line \($0)" }.joined(separator: "\n")
    q = ask(long, timeout: 2); await wait(1)
    check(d.model.state.approvals.first?.detail.contains(long) == true, "the complete long request is retained")
    picture("long")
    // A real client timeout closes the socket without relying on signal delivery.
    // Allow the next periodic prune to observe its disconnect.
    for _ in 0..<30 where !d.model.state.approvals.isEmpty { await wait(0.1) }
    check(d.model.state.approvals.isEmpty, "the card leaves when the caller does")

    d.model.goAway(.asleep, for: 3600); await wait(0.3)
    check(d.panel.isVisible && d.model.isAsleep, "asleep, it stays on the desktop"); picture("asleep")
    await click(body); check(!d.model.isAway && !d.model.listOpen, "a click wakes it")
    d.model.goAway(.hidden, for: 3600); await wait(0.3)
    check(!d.panel.isVisible, "hiding takes it off the desktop")
    q = ask("echo asleep"); r = await answer(q)
    check(r != "(no answer)" && !r.contains("\"allow\"") && d.model.isAway, "hidden for an hour, it hands requests straight back to the agent")
    d.model.goAway(.hidden, for: nil); await wait(0.2)
    q = ask("echo wake up"); await wait(0.5)
    check(!d.model.isAway && d.panel.isVisible && d.model.state.approvals.count == 1, "a request brings it back when hidden until needed")
    q.0.terminate()
    for _ in 0..<30 where !d.model.state.approvals.isEmpty { await wait(0.1) }
    d.model.goAway(.hidden, for: 3600); await wait(0.2)
    let woke = await Task.detached { wakeRunning() }.value
    check(woke && !d.model.isAway, "pokepop wake brings it back")
    await wait(0.3); check(d.panel.isVisible, "and it is on the desktop again")

    let m = d.model, key = m.line.key
    check(m.growth.points(key) == 0, "requests sent by hand earn nothing")
    check(m.companion.isEgg, "a new companion starts as an egg")
    // Days of ordinary work, as if a real agent had sent them.
    var day = Date()
    func work(until level: Int) {
        m.grow { g in
            var got = 0
            while g.level(key) < level {
                for i in 0..<10 {
                    let t = day.addingTimeInterval(Double(i) * 900)
                    g.record(["hook_event_name": "UserPromptSubmit", "session_id": "s\(i)"], for: key, now: t)
                    got += g.record(["hook_event_name": "Stop", "session_id": "s\(i)"], for: key, now: t.addingTimeInterval(360))
                }
                day += 86_400
            }
            return got
        }
    }
    work(until: 2)
    check(m.evolution?.from.isEgg == true && !m.companion.isEgg, "the egg hatches at level 2")
    if let e = m.evolution {
        // The live window's snapshot leaves out SwiftUI effects, so these frames are drawn directly.
        for (n, k) in [("hatch-1", 0.4), ("hatch-2", 1.7), ("hatch-3", 2.3), ("hatch-4", 2.9), ("hatch-5", 3.5)] {
            write(PetView(model: m, frozenAt: 0.5, now: e.at.addingTimeInterval(k)), to: out + "/" + n + ".png")
        }
    }
    await wait(3.6); picture("hatched")
    await click(body); check(m.evolution == nil, "a click on the pet closes the card")
    work(until: 10)
    if m.line.stages == 3 {
        check(m.evolution == nil && m.stage == 1 && m.asksToEvolve, "level 10 asks before evolving")
        await wait(0.9); picture("ready")
        m.askLater = m.level
        check(!m.asksToEvolve && m.stage == 1, "not now keeps it as it is")
        m.askLater = nil
        m.evolve()
        check(m.evolution != nil && m.stage == 2, "yes evolves it")
        await wait(3.6); picture("evolved")
        let offset = max(0, CreatureView.height - CreatureView.top(of: m.companion) - 14)
        await click(NSPoint(x: 304, y: 216 - offset))
        check(m.evolution == nil, "OK closes the evolution summary")
    }
    if !m.listOpen { await click(body) }
    check(m.listOpen && m.evolution == nil, "the session list opens after evolution")
    picture("growth")
    let gallery = LazyVGrid(columns: [.init(.fixed(300), spacing: 24), .init(.fixed(300))], spacing: 24) {
        ForEach(DialogueSkin.allCases, id: \.self) { skin in
            VStack(spacing: 16) {
                Text(skin.rawValue).font(.headline)
                Card(speaker: "Lv. \(m.level)") { GrowthHeader(model: m) }.environment(\.dialogueSkin, skin)
            }
        }
    }
    .frame(width: 624).padding(24).background(Color(red: 0.91, green: 0.96, blue: 1))
    .environment(\.colorScheme, .light)
    write(gallery, to: out + "/skins.png")
    var several = PetState()
    for (id, app, project, prompt, end) in [("a", "claude", "weather-app", "Add a five-day forecast to the home screen", "Stop"),
                                             ("b", "codex", "recipe-box", "Let people save recipes offline", "PreToolUse"),
                                             ("c", "cursor", "portfolio-site", "Fix the broken image on the about page", "PermissionRequest"),
                                             ("d", "claude", "trail-notes", "Upgrade the map library", "StopFailure")] {
        let base: [String: Any] = ["session_id": id, "cwd": "/w/" + project, AgentApp.key: app]
        several.apply(base.merging(["hook_event_name": "UserPromptSubmit", "prompt": prompt]) { $1 })
        several.apply(base.merging(["hook_event_name": end, "tool_name": "Bash", "tool_input": ["command": "npm test"]]) { $1 })
    }
    several.report(.muse, .working, task: "Plan a weekend in Kyoto")
    several.report(.grokbot, .done, task: "Summarize this week's AI news")
    // A ScrollView draws nothing off screen, so the rows are laid out here as the list shows them.
    write(Card(width: 284, speaker: "Lv. \(m.level)") {
              VStack(alignment: .leading, spacing: 8) {
                  GrowthHeader(model: m)
                  Rectangle().fill(Color.blue.opacity(0.15)).frame(height: 1)
                  VStack(spacing: 4) { ForEach(several.ordered) { SessionRow(session: $0) } }
              }
          }
            .padding(24).background(Color(red: 0.91, green: 0.96, blue: 1)).environment(\.colorScheme, .light),
          to: out + "/sessions.png")
    // Idle sessions fold into one line under the ones that need looking at.
    var quiet = several
    for (id, project) in [("e", "garden-planner"), ("f", "budget-sheet"), ("g", "photo-sorter")] {
        quiet.apply(["session_id": id, "cwd": "/w/" + project, AgentApp.key: "claude", "hook_event_name": "SessionStart"])
    }
    write(SessionList(speaker: "Lv. \(m.level)", sessions: quiet.ordered, open: { _ in }, header: GrowthHeader(model: m), frozen: true)
            .padding(24).background(Color(red: 0.91, green: 0.96, blue: 1)).environment(\.colorScheme, .light),
          to: out + "/sessions-idle.png")
    if m.listOpen { await click(body) }

    await drag(to: NSPoint(x: screen.maxX + 500, y: screen.maxY - 150), from: body)
    check(d.model.cardBelow, "at the top of the screen the card goes below")
    check(d.panel.frame.maxY - 12 >= screen.maxY - 1, "it can be dragged all the way to the top")
    check(d.panel.frame.maxY <= screen.maxY + 13 && d.panel.frame.maxX <= screen.maxX + 13, "it cannot be lost off screen")
    q = ask("echo top"); await wait(1.2); picture("top"); q.0.terminate(); await wait(0.6)
    await drag(to: NSPoint(x: screen.minX - 900, y: screen.minY - 900), from: NSPoint(x: 160, y: 380))
    check(!d.model.cardBelow && d.panel.frame.minY >= screen.minY - 13, "back at the bottom the card goes above")
    d.model.browse()
    await wait(0.6)
    let picker = NSApp.windows.first { $0.title == "Choose a Pokémon" && $0.isVisible }
    check(picker != nil, "the Pokémon browser opens")
    if let picker {
        picture("picker", window: picker)
        picker.close()
    }
    d.server.stop()
    exit(failed ? 1 : 0)
}
#endif
