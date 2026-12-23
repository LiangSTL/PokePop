#if DEBUG
import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import PetCore

/// Records the README demo from the real app. Events go through the hook socket, every click goes to the real window,
/// and each frame draws the live window's view on a made-up desktop inside a laptop, with a camera that moves in.
/// Growth is simulated the way the self-test does it and never saved. `docs/make-demo.sh` runs this, adds sound and encodes.
@MainActor func recordDemo(_ d: AppDelegate, out: String) async {
    let m = d.model
    while d.panel == nil { try? await Task.sleep(for: .seconds(0.1)) }
    try? await Task.sleep(for: .seconds(0.5))
    d.savesPosition = false
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    // At the bottom of the screen, so cards open above the pet.
    if let s = NSScreen.main?.visibleFrame { d.panel.setFrameOrigin(NSPoint(x: s.midX, y: s.minY + 40)) }
    m.cardBelow = false
    // Clicks are sent to the window, not made with the real mouse, so a press must never drag it off to the pointer.
    let panel = d.panel!
    // The frames draw the window's view, so the real window can stay out of the way of the person's own mouse.
    panel.ignoresMouseEvents = true
    panel.alphaValue = 0.02
    d.pointer = { NSPoint(x: panel.frame.minX + 192, y: panel.frame.minY + 60) }
    // The same frame every time; the person's own choice is put back at the end.
    let savedSkin = UserDefaults.standard.string(forKey: "dialogueSkin")
    UserDefaults.standard.set(DialogueSkin.galar.rawValue, forKey: "dialogueSkin")

    var failed = false
    func check(_ ok: @autoclosure () -> Bool, _ what: String) {
        let ok = ok()
        print(ok ? "ok    " : "FAIL  ", what); if !ok { failed = true }
    }
    var day = Date().addingTimeInterval(-60 * 86_400)
    /// Days of ordinary work, as if a real agent had sent them.
    func work(until level: Int) {
        m.grow { g in
            var got = 0
            while g.level(m.line.key) < level {
                for i in 0..<10 {
                    let t = day.addingTimeInterval(Double(i) * 900)
                    g.record(["hook_event_name": "UserPromptSubmit", "session_id": "s\(i)"], for: m.line.key, now: t)
                    got += g.record(["hook_event_name": "Stop", "session_id": "s\(i)"], for: m.line.key, now: t.addingTimeInterval(360))
                }
                day += 86_400
            }
            return got
        }
    }
    // A few hatched friends to switch between later. The story's own Pokémon starts as an egg.
    let pikachu = m.chosen
    let friends = ["0001", "0004", "0007", "0133", "0054", "0092", "0147"].compactMap(Catalog.companion)
    for f in friends { try? m.choose(f); work(until: 2); m.evolution = nil }
    try? m.choose(pikachu); m.evolution = nil; m.cheerUntil = .distantPast; m.askLater = nil
    check(m.companion.isEgg, "the story starts with an egg")
    try? await Task.sleep(for: .seconds(0.3))

    let screen = CGSize(width: 960, height: 600)
    // Where the window sits on the recorded desktop, in top-left coordinates.
    let window = CGPoint(x: screen.width - PetView.size.width - 30, y: screen.height - PetView.size.height - 2)
    func onScreen(_ p: NSPoint) -> CGPoint { CGPoint(x: window.x + p.x, y: window.y + PetView.size.height - p.y) }
    /// A small companion leaves room above it, and its cards move down into it.
    func drop() -> CGFloat { max(0, CreatureView.height - CreatureView.top(of: m.companion) - 14) }
    let body = NSPoint(x: 192, y: 60)
    let backdrop = ImageRenderer(content: Backdrop()); backdrop.scale = 1.5
    let wallpaper = ImageRenderer(content: Wallpaper(size: screen)); wallpaper.scale = 2
    let plain = ImageRenderer(content: Backdrop(laptop: false)); plain.scale = 1.5
    let stage = (backdrop.cgImage!, wallpaper.cgImage!, plain.cgImage!)

    let start = Date()
    func elapsed() -> Double { Date().timeIntervalSince(start) }
    func at(_ t: Double) async {
        let wait = t - elapsed()
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
    }
    func ease(_ k: Double) -> Double { let k = min(1, max(0, k)); return k * k * (3 - 2 * k) }

    // Everything the frames show besides the window, and the sounds to add.
    var text = "", textAt = 0.0
    func say(_ s: String) { text = s; textAt = elapsed() }
    var terminal: [TermLine] = [], typed = ""
    var cues: [(Double, String)] = []
    func cue(_ s: String) { cues.append((elapsed(), s)) }
    var pointer: (t0: Double, t1: Double, from: CGPoint, to: CGPoint)?
    let offstage = CGPoint(x: screen.width * 0.5, y: screen.height + 40)
    func pointerAt(_ t: Double) -> CGPoint? {
        guard let p = pointer else { return nil }
        let e = ease((t - p.t0) / (p.t1 - p.t0))
        return CGPoint(x: p.from.x + (p.to.x - p.from.x) * e, y: p.from.y + (p.to.y - p.from.y) * e)
    }
    func point(to p: CGPoint, over s: Double) { pointer = (elapsed(), elapsed() + s, pointerAt(elapsed()) ?? offstage, p) }
    var camera = (t0: 0.0, t1: 0.0, from: Shot.wide, to: Shot.wide)
    func shotAt(_ t: Double) -> Shot { camera.from.mix(camera.to, ease((t - camera.t0) / max(0.01, camera.t1 - camera.t0))) }
    func film(_ s: Shot, over d: Double = 0.9) { camera = (elapsed(), elapsed() + d, shotAt(elapsed()), s) }

    var clickAt: (Double, CGPoint)?
    /// A step flies from its line in the terminal to the pet, which then shows what it is doing.
    var sparks: [(t0: Double, from: CGPoint, label: String, symbol: String, line: Int)] = []
    var bursts: [(t0: Double, at: CGPoint)] = []
    /// Just above the pet's head, on the desktop.
    func head() -> CGPoint { onScreen(NSPoint(x: 192, y: 118)) }
    func fx(at t: Double) -> Fx {
        var f = Fx(); f.badgeAt = head()
        for s in sparks {
            let d = t - s.t0
            if d >= 0 && d < 0.9 { f.flash = (s.line, 1 - d / 0.9) }
            if d >= 0 && d < 0.45 {
                // An arc over the desktop, with a short trail.
                for i in 0..<4 {
                    let k = ease(max(0, d - Double(i) * 0.035) / 0.45)
                    let to = head()
                    let p = CGPoint(x: s.from.x + (to.x - s.from.x) * k, y: s.from.y + (to.y - s.from.y) * k - 50 * sin(.pi * k))
                    f.dots.append((p, CGFloat(14 - i * 3), 1 - Double(i) * 0.22))
                }
            }
            if d >= 0.45 && d < 0.85 { f.rings.append((head(), (d - 0.45) / 0.4)) }
            if d >= 0.45 && d < 1.65 {
                let k = d - 0.45
                f.badge = (s.label, s.symbol, ease(k / 0.25), k > 0.95 ? 1 - (k - 0.95) / 0.25 : 1)
            }
        }
        for b in bursts where t - b.t0 >= 0 && t - b.t0 < 0.8 { f.stars.append((b.at, (t - b.t0) / 0.8)) }
        return f
    }
    /// Where line `i` of the terminal ends, on the desktop.
    func lineEnd(_ i: Int, _ text: String) -> CGPoint {
        CGPoint(x: terminalAt.x + 14 + Double(text.count) * 7.9 + 10, y: terminalAt.y + 28 + 14 + Double(i) * 20.5 + 8)
    }
    func step(_ tool: String, _ text: String, _ label: String, _ symbol: String) {
        hook("PreToolUse", ["tool_name": tool]); line(text, .step)
        sparks.append((elapsed(), lineEnd(terminal.count - 1, text), label, symbol, terminal.count - 1)); cue("zap")
    }
    var outroAt = Double.infinity
    /// The agent a click on a row brought to the front, and when.
    var front: (Session, Double)?
    /// Codex's row in the open list, the third of five, in window points: in the live window, whose list scrolls, and as drawn.
    func codexRow() -> NSPoint { NSPoint(x: 150, y: 275 - drop()) }
    func codexRowShown() -> NSPoint { NSPoint(x: 150, y: 318 - drop()) }
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint) {
        d.panel.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: d.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    /// Moves the pointer to a point of the window and clicks it there.
    /// `shown` is where the frames draw the same spot, when it differs: a long list scrolls in the window but is drawn whole.
    func click(_ p: NSPoint, after move: Double = 0.6, shown: NSPoint? = nil) async {
        point(to: onScreen(shown ?? p), over: move)
        try? await Task.sleep(for: .seconds(move + 0.1))
        m.cardBelow = false // the window lays its card out above the pet, as the frames show it
        clickAt = (elapsed(), onScreen(shown ?? p)); cue("click")
        mouse(.leftMouseDown, p); try? await Task.sleep(for: .seconds(0.08)); mouse(.leftMouseUp, p)
        try? await Task.sleep(for: .seconds(0.35))
    }

    /// Sends one event through the hook socket, as an agent's hook would.
    func send(_ event: [String: Any], wait: Int = 1) -> (Process, Pipe) {
        let p = Process(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl"); p.standardOutput = o
        let body = String(decoding: try! JSONSerialization.data(withJSONObject: event), as: UTF8.self)
        p.arguments = ["-s", "--max-time", String(wait), "--unix-socket", socketPath, "-d", body, "http://pet/event"]
        try! p.run()
        return (p, o)
    }
    let claude: [String: Any] = ["session_id": "demo-1", "cwd": "/demo/trail-notes"]
    func hook(_ name: String, _ extra: [String: Any] = [:]) { _ = send(claude.merging(["hook_event_name": name]) { $1 }.merging(extra) { $1 }) }
    /// The socket names the agent from the process that sent the event, so sessions in the other apps are added directly.
    func other(_ id: String, _ app: AgentApp, _ project: String, _ prompt: String, _ tool: String) {
        let base: [String: Any] = ["session_id": id, "cwd": "/demo/" + project, AgentApp.key: app.rawValue]
        m.state.apply(base.merging(["hook_event_name": "UserPromptSubmit", "prompt": prompt]) { $1 })
        m.state.apply(base.merging(["hook_event_name": "PreToolUse", "tool_name": tool]) { $1 })
    }

    // Frames: 30 a second, written off the main thread.
    let writer = DispatchQueue(label: "demo-frames")
    var times: [Double] = [], recording = true
    var lastLook = "", lookStarted = Date()
    let frames = Task { @MainActor in
        while recording {
            let t = elapsed(), now = Date()
            if m.cardBelow { m.cardBelow = false }
            let look = "\(m.isAsleep ? Mood.asleep : m.state.mood(now: now))\(m.companion.id)"
            if look != lastLook { lastLook = look; lookStarted = now }
            let skin = DialogueSkin(rawValue: UserDefaults.standard.string(forKey: "dialogueSkin") ?? "") ?? .galar
            let scene = DemoScene(backdrop: stage.0, wallpaper: stage.1, model: m, time: now.timeIntervalSince(lookStarted), now: now,
                                  window: window, screen: screen, shot: shotAt(t), skin: skin,
                                  text: String(text.prefix(Int((t - textAt) * 48))), textDone: (t - textAt) * 48 >= Double(text.count),
                                  blink: Int(t * 2.5) % 2 == 0,
                                  terminal: terminal, typed: typed, cursorOn: Int(t * 2) % 2 == 0,
                                  plain: stage.2, outro: ease((t - outroAt) / 1.2),
                                  front: front.map { ($0.0, min(1, (t - $0.1) / 0.35)) }, fx: fx(at: t),
                                  pointer: pointerAt(t), ring: clickAt.flatMap { t - $0.0 < 0.45 ? ($0.1, (t - $0.0) / 0.45) : nil })
            let r = ImageRenderer(content: scene); r.scale = 1.5
            if let image = r.cgImage {
                let file = URL(fileURLWithPath: String(format: "%@/%05d.png", out, times.count))
                times.append(t)
                writer.async {
                    guard let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
                    CGImageDestinationAddImage(dest, image, nil); CGImageDestinationFinalize(dest)
                }
            }
            try? await Task.sleep(for: .seconds(max(0.001, Double(times.count) / 30 - elapsed())))
        }
    }

    let card = { (y: CGFloat, zoom: CGFloat) in Shot(zoom: zoom, focus: onScreen(NSPoint(x: 172, y: y))) }
    /// The pet with a card just above it.
    let both = { Shot(zoom: 1.6, focus: onScreen(NSPoint(x: 180, y: 195 - drop() / 2))) }
    func line(_ s: String, _ kind: TermLine.Kind) { terminal.append(TermLine(text: s, kind: kind)) }

    terminal = [TermLine(text: "~/trail-notes  claude", kind: .prompt)]
    cue("music")

    // 1. An egg appears on the desktop, and hatches.
    say("...?")
    film(both(), over: 1.6)
    await at(0.9)
    work(until: 2); cue("evolve")
    check(m.evolution?.from.isEgg == true, "the egg hatches")
    await at(0.9 + PetModel.evolving - 0.3)
    bursts.append((elapsed() + 0.3, onScreen(NSPoint(x: 192, y: 85)))); cue("sparkle")
    await at(0.9 + PetModel.evolving)
    cue("cry:0172")
    say("Hi! I'm Pichu. I'll keep an eye on your coding agents for you.")
    await at(5.6); await click(body, after: 0.5)
    check(m.evolution == nil, "a click closes the hatching card")
    point(to: offstage, over: 0.6)
    // In on the terminal while the task is typed.
    film(Shot(zoom: 1.5, focus: CGPoint(x: 440, y: 280)), over: 0.9)

    // 2. You give Claude Code a task, and Pichu acts it out.
    for c in "Add an offline mode to the trail map" { typed.append(c); cue("type"); try? await Task.sleep(for: .seconds(0.028)) }
    await at(7.7)
    line("> " + typed, .input); typed = ""
    hook("UserPromptSubmit", ["prompt": "Add an offline mode to the trail map"])
    say("Claude is on it! Watch me copy every step.")
    // Both the terminal and the pet stay in the picture, so each step can be seen flying across.
    film(Shot(zoom: 1.45, focus: CGPoint(x: 560, y: 380)), over: 1.0)
    await at(8.3); step("Read", "⏺ Read src/map/tiles.ts", "Reading", "book.fill")
    await at(9.0); step("Edit", "⏺ Update src/map/offline.ts", "Editing", "pencil")
    await at(9.7); step("Bash", "⏺ Bash npm run test", "Testing", "testtube.2")
    for h in ["h1", "h2"] { hook("SubagentStart", ["agent_id": h]) }
    other("demo-2", .codex, "recipe-box", "Write tests for the shopping list export", "Bash")
    other("demo-3", .cursor, "pixel-weather", "Make the forecast cards fit small screens", "Edit")
    // Agents in the cloud report through the relay, which ends in this same call.
    m.state.report(.muse, .working, task: "Plan a weekend in Kyoto")
    m.state.report(.grokbot, .working, task: "Summarize this week's AI news")

    // 3. Claude needs a yes, and you give it without leaving what you are doing.
    await at(11.4)
    let command = "npm run test -- --grep \"offline tiles\" && npm run build"
    let asking = send(claude.merging(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["command": command]]) { $1 }, wait: 20)
    line("  Waiting for permission...", .dim)
    cue("alert"); cue("cry:0172")
    say("Claude needs your OK to run this. Answer right here!")
    try? await Task.sleep(for: .seconds(0.2))
    film(card(262 - drop(), 1.7), over: 0.7)
    await at(13.2); await click(NSPoint(x: 90, y: 224 - drop()), after: 0.8)
    cue("allow")
    for _ in 0..<30 where asking.0.isRunning { try? await Task.sleep(for: .seconds(0.05)) }
    if asking.0.isRunning { asking.0.terminate() }
    let reply = String(decoding: asking.1.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    check(reply.contains("\"allow\""), "the click answered allow")
    terminal.removeLast(); line("  ✓ Allowed", .ok)
    hook("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": command]])

    // 4. Every agent you use reports to the same Pokémon, on this Mac or in the cloud.
    await at(14.3); film(.wide, over: 0.5)
    // The answered card needs a moment to leave the window before the pet takes clicks again.
    await at(15.0)
    await click(body, after: 0.5)
    if !m.listOpen { print("note   a click on the pet was not taken; clicking again"); await click(body, after: 0.1) }
    check(m.listOpen, "a click opens the session list")
    check(m.state.ordered.count == 5, "five agents are in the list")
    cue("open")
    say("Claude, Codex, Cursor, Muse, Grok Bot... I keep an eye on all of them!")
    let listShot = { Shot(zoom: 1.25, focus: onScreen(NSPoint(x: 172, y: 330 - drop()))) }
    film(listShot(), over: 0.6)
    point(to: offstage, over: 0.6)

    // 5. They finish one by one, and each row turns green.
    await at(18.2)
    m.state.report(.muse, .done, task: nil); cue("done")
    say("Muse is done! Finished ones turn green, so you know at a glance.")
    await at(19.0); m.state.apply(["hook_event_name": "Stop", "session_id": "demo-3"]); cue("done")
    await at(19.7); m.state.apply(["hook_event_name": "Stop", "session_id": "demo-2"]); cue("done")
    await at(20.4); m.state.report(.grokbot, .done, task: nil); cue("done")
    await at(21.4)
    for h in ["h1", "h2"] { hook("SubagentStop", ["agent_id": h]) }
    hook("Stop")
    line("⏺ Done. Offline mode is ready.", .ok)
    cue("fanfare"); cue("cry:0172")
    say("Everyone's done! Yay!")
    try? await Task.sleep(for: .seconds(0.3))
    check(m.state.ordered.allSatisfy { $0.status == .done }, "every row says Finished")

    // 6. A click on a row takes you to that agent.
    await at(23.6)
    say("Click one to jump straight to it.")
    var opened: Session?
    m.demoOpen = { s in opened = s; front = (s, elapsed()) }
    // The rows run from the newest finish down: Claude, Grok Bot, Codex, Cursor, Muse.
    await click(codexRow(), after: 0.8, shown: codexRowShown())
    check(opened?.app == .codex, "a click on Codex's row opens Codex")
    cue("open")
    film(Shot(zoom: 1.15, focus: CGPoint(x: 470, y: 300)), over: 0.8)
    try? await Task.sleep(for: .seconds(0.5))
    say("There's Codex, with the work it just finished.")
    await at(27.4)
    await click(body, after: 0.6)
    if m.listOpen { print("note   a click on the pet was not taken; clicking again"); await click(body, after: 0.1) }
    check(!m.listOpen, "a click on the pet closes the list")
    point(to: offstage, over: 0.6)

    // 7. All that work pays off.
    await at(28.0)
    front = nil; m.demoOpen = nil
    work(until: 10); cue("levelup")
    check(m.asksToEvolve, "at level 10 it asks before evolving")
    say("All that work paid off. Something is happening...!")
    film(both(), over: 0.6)
    await at(29.2); await click(NSPoint(x: 64, y: 222 - drop()), after: 0.6)
    check(m.evolution != nil && m.stage == 2, "Evolve evolves it")
    cue("evolve")
    point(to: offstage, over: 0.8)
    await at(30.0 + PetModel.evolving); cue("cry:0025")
    say("Pichu evolved into Pikachu!")
    await at(34.2); await click(body, after: 0.4)
    check(m.evolution == nil, "a click closes the evolution card")
    point(to: offstage, over: 0.5)

    // 8. Any partner you like, in any dialogue box.
    await at(34.6)
    say("Over 1,000 Pokémon available. Pick your partner!")
    film(Shot(zoom: 1.6, focus: onScreen(NSPoint(x: 190, y: 170))), over: 0.4)
    for f in friends {
        try? m.choose(f); cue("pop"); cue("cry:" + f.id)
        try? await Task.sleep(for: .seconds(0.38))
    }
    try? m.choose(pikachu); cue("pop"); cue("cry:0025")
    check(m.companion.name == "Pikachu", "back to Pikachu")
    await at(37.8)
    await click(body, after: 0.3)
    say("You can dress up my dialogue box, too!")
    film(card(312 - drop(), 1.3), over: 0.4)
    for skin in DialogueSkin.allCases.filter({ $0 != .galar }) + [.galar] {
        UserDefaults.standard.set(skin.rawValue, forKey: "dialogueSkin"); cue("tick")
        try? await Task.sleep(for: .seconds(0.3))
    }
    await click(body, after: 0.3)
    point(to: offstage, over: 0.5)
    film(.wide, over: 0.9)
    say("See you on your desktop!")
    cue("cry:0025")
    // The end card: what it is, and how to get it.
    await at(43.2)
    outroAt = elapsed(); cue("fanfare")
    await at(48.6)

    recording = false
    _ = await frames.value
    writer.sync {}
    // Each frame lasts until the next one, so ffmpeg plays it at the speed it happened.
    var list = ""
    for (i, t) in times.enumerated() {
        let next = i + 1 < times.count ? times[i + 1] : t + 1.0 / 30
        list += String(format: "file '%05d.png'\nduration %.4f\n", i, next - t)
    }
    list += String(format: "file '%05d.png'\n", times.count - 1)
    try? list.write(toFile: out + "/frames.txt", atomically: true, encoding: .utf8)
    let sounds = cues.map { String(format: "%.3f %@", $0.0, $0.1) }.joined(separator: "\n")
    try? (sounds + String(format: "\n%.3f end\n", times.last ?? 0)).write(toFile: out + "/cues.txt", atomically: true, encoding: .utf8)
    print("\(times.count) frames, \(String(format: "%.1f", times.last ?? 0)) s")
    if let skin = savedSkin { UserDefaults.standard.set(skin, forKey: "dialogueSkin") } else { UserDefaults.standard.removeObject(forKey: "dialogueSkin") }
    UserDefaults.standard.synchronize() // written before the exit below
    for id in ["demo-1", "demo-2", "demo-3"] { m.state.apply(["hook_event_name": "SessionEnd", "session_id": id]) }
    d.server.stop()
    exit(failed ? 1 : 0)
}

/// Sparks, rings, sparkles and the little sign that tells what the pet is doing, drawn over the desktop.
private struct Fx {
    var dots: [(CGPoint, CGFloat, Double)] = []
    var rings: [(CGPoint, Double)] = []
    var stars: [(CGPoint, Double)] = []
    /// What the pet is doing: the word, its symbol, how far it has risen, and how much it shows.
    var badge: (String, String, Double, Double)?
    var flash: (Int, Double)?
    var badgeAt = CGPoint.zero
    static let gold = Color(red: 1, green: 0.84, blue: 0.2)

    @ViewBuilder var view: some View {
        ForEach(Array(dots.enumerated()), id: \.offset) { _, d in
            Rectangle().fill(Fx.gold).overlay(Rectangle().stroke(.white, lineWidth: 1.5))
                .frame(width: d.1, height: d.1).rotationEffect(.degrees(45))
                .shadow(color: Fx.gold.opacity(0.8), radius: 5).opacity(d.2).position(d.0)
        }
        ForEach(Array(rings.enumerated()), id: \.offset) { _, r in
            Circle().stroke(Fx.gold.opacity(1 - r.1), lineWidth: 4).frame(width: 20 + 90 * r.1, height: 20 + 90 * r.1).position(r.0)
        }
        ForEach(Array(stars.enumerated()), id: \.offset) { _, s in
            ForEach(0..<14, id: \.self) { i in
                let a = Double(i) / 14 * 2 * .pi + 0.3, r = 24 + 100 * sqrt(s.1) * (i % 2 == 0 ? 1 : 0.65)
                Rectangle().fill(i % 3 == 0 ? .white : Fx.gold).frame(width: 10, height: 10)
                    .opacity(1 - s.1 * s.1).position(x: s.0.x + cos(a) * r, y: s.0.y + sin(a) * r - 20 * s.1)
            }
        }
        if let (label, symbol, up, shown) = badge {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 17, weight: .bold))
                Text(label).font(Dialogue.title(21))
            }
            .foregroundStyle(Color(red: 0.12, green: 0.14, blue: 0.2))
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Capsule().fill(.white))
            .overlay(Capsule().stroke(Fx.gold, lineWidth: 2.5))
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            .scaleEffect(0.6 + 0.4 * up).opacity(shown)
            .position(badgeAt).offset(y: -34 * up)
        }
    }
}

struct TermLine {
    enum Kind { case prompt, input, step, dim, ok }
    let text: String
    let kind: Kind
}

/// How far the camera has moved in, and the point of the desktop it centers.
private struct Shot {
    var zoom: CGFloat
    var focus: CGPoint
    static let wide = Shot(zoom: 1, focus: CGPoint(x: 480, y: 300))
    func mix(_ o: Shot, _ k: Double) -> Shot {
        Shot(zoom: zoom + (o.zoom - zoom) * k, focus: CGPoint(x: focus.x + (o.focus.x - focus.x) * k, y: focus.y + (o.focus.y - focus.y) * k))
    }
}

private let frameSize = CGSize(width: 1280, height: 800)
private let mint = Color(red: 0.70, green: 0.90, blue: 0.77)
/// The laptop screen, inside the frame.
private let display = CGRect(x: 200, y: 48, width: 880, height: 550)
/// The terminal's top-left corner on the desktop, near enough to the pet that one shot holds both.
private let terminalAt = CGPoint(x: 200, y: 140)

/// The laptop on a mint backdrop, its screen, and the story box under it.
private struct DemoScene: View {
    let backdrop: CGImage
    let wallpaper: CGImage
    let model: PetModel
    let time: Double
    let now: Date
    let window: CGPoint
    let screen: CGSize
    let shot: Shot
    let skin: DialogueSkin
    let text: String
    let textDone: Bool
    let blink: Bool
    let terminal: [TermLine]
    let typed: String
    let cursorOn: Bool
    let plain: CGImage
    let outro: Double
    let front: (Session, Double)?
    let fx: Fx
    let pointer: CGPoint?
    let ring: (CGPoint, Double)?

    var body: some View {
        // The camera moves the whole laptop: the focus, a point on the screen, comes to the middle of the picture.
        let k = display.width / screen.width
        let z = 1 + (shot.zoom - 1) * 1.2
        let f = CGPoint(x: display.minX + shot.focus.x * k, y: display.minY + shot.focus.y * k)
        let x = min(0, max(frameSize.width * (1 - z), frameSize.width / 2 - f.x * z))
        let y = min(0, max(frameSize.height * (1 - z), 300 - f.y * z))
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Image(decorative: backdrop, scale: 1.5)
                world
                    .scaleEffect(k, anchor: .topLeading)
                    .frame(width: display.width, height: display.height, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .offset(x: display.minX, y: display.minY)
            }
            .frame(width: frameSize.width, height: frameSize.height, alignment: .topLeading)
            .scaleEffect(z, anchor: .topLeading).offset(x: x, y: y)
            // A soft band behind the story box, so they read over a close-up.
            LinearGradient(colors: [mint.opacity(0), mint.opacity(0.92), mint], startPoint: .top, endPoint: .bottom)
                .frame(width: frameSize.width, height: 190).offset(y: 610)
            if !text.isEmpty {
                Card(width: 620, speaker: model.companion.isEgg ? "Egg" : model.companion.name) {
                    HStack(alignment: .lastTextBaseline) {
                        Text(text).font(Dialogue.title(21)).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .topLeading)
                        Text("▼").font(.system(size: 11)).opacity(textDone && blink ? 1 : 0)
                    }
                }
                .environment(\.dialogueSkin, skin)
                .environment(\.cardAbovePet, false)
                .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                .offset(x: (frameSize.width - 620) / 2, y: 676)
            }
            if outro > 0 { endCard }
        }
        .frame(width: frameSize.width, height: frameSize.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
    }

    /// The last card: the companion, what PokéPop is, and the one line that installs it.
    private var endCard: some View {
        let deep = Color(red: 0.09, green: 0.27, blue: 0.18)
        // The laptop fades away first, then the card comes in, so the companion is never there twice.
        let away = min(1, outro * 2), card = max(0, outro * 2 - 1)
        return ZStack(alignment: .topLeading) {
            Image(decorative: plain, scale: 1.5).opacity(away)
            PetView(model: model, frozenAt: time, now: now)
                .environment(\.dialogueSkin, skin)
                .scaleEffect(1.5, anchor: .topLeading)
                .offset(x: 640 - 192 * 1.5, y: 222 - (PetView.size.height - 60) * 1.5)
                .offset(y: 14 * (1 - card)).opacity(card)
            VStack(spacing: 0) {
                Text("PokéPop").font(Dialogue.title(64)).foregroundStyle(deep)
                Text("A Pokémon on your desktop that keeps an eye on your coding agents.")
                    .font(.system(size: 21, weight: .medium)).foregroundStyle(deep.opacity(0.72))
                    .padding(.top, 10)
                HStack(spacing: 12) {
                    Text("$").foregroundStyle(.white.opacity(0.45))
                    Text(verbatim: "curl -fsSL https://github.com/LiangSTL/PokePop/raw/main/install.sh | sh")
                        .foregroundStyle(.white)
                }
                .font(.system(size: 16, weight: .medium, design: .monospaced))
                .padding(.horizontal, 22).padding(.vertical, 16)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.11, green: 0.12, blue: 0.14)))
                .shadow(color: deep.opacity(0.25), radius: 14, y: 6)
                .padding(.top, 34)
                HStack(spacing: 10) {
                    Text("Get it on GitHub").font(Dialogue.title(22)).foregroundStyle(.white)
                        .padding(.horizontal, 22).padding(.vertical, 11)
                        .background(Capsule().fill(deep))
                    Text(verbatim: "github.com/LiangSTL/PokePop").font(Dialogue.title(22)).foregroundStyle(deep)
                        .padding(.leading, 6)
                }
                .padding(.top, 28)
            }
            .frame(width: frameSize.width)
            .offset(y: 330 + 16 * (1 - card)).opacity(card)
        }
        .frame(width: frameSize.width, height: frameSize.height, alignment: .topLeading)
    }

    private var world: some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: wallpaper, scale: 2)
            menuBar
            Terminal(lines: terminal, typed: typed, cursorOn: cursorOn, flash: fx.flash).offset(x: terminalAt.x, y: terminalAt.y)
            if let (s, k) = front {
                AgentWindow(session: s).opacity(k).scaleEffect(0.94 + 0.06 * k).offset(x: 150, y: 96 + 12 * (1 - k))
            }
            PetView(model: model, frozenAt: time, now: now)
                .environment(\.dialogueSkin, skin)
                .offset(x: window.x, y: window.y)
            fx.view
            if let (p, k) = ring {
                Circle().stroke(.white.opacity(0.95 * (1 - k)), lineWidth: 2.5)
                    .frame(width: 12 + 26 * k, height: 12 + 26 * k).position(p)
            }
            if let pointer {
                Arrow().fill(.black).overlay(Arrow().stroke(.white, lineWidth: 1.3))
                    .frame(width: 13, height: 20)
                    .scaleEffect(ring.map { $0.1 < 0.3 ? 0.86 : 1 } ?? 1, anchor: .topLeading)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .offset(x: pointer.x, y: pointer.y)
            }
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
    }

    private var menuBar: some View {
        HStack(spacing: 18) {
            Image(systemName: "apple.logo").font(.system(size: 14))
            Text(front?.0.app.name ?? "Terminal").font(.system(size: 13, weight: .bold))
            ForEach(["Shell", "Edit", "View", "Window", "Help"], id: \.self) { Text($0).font(.system(size: 13)) }
            Spacer()
            Image(nsImage: StatusMenu.ball).renderingMode(.template).interpolation(.none)
            Image(systemName: "wifi").font(.system(size: 13, weight: .semibold))
            Image(systemName: "battery.100percent").font(.system(size: 15))
            Text("Mon 9:41 AM").font(.system(size: 13, weight: .medium))
        }
        .foregroundStyle(Color(red: 0.08, green: 0.12, blue: 0.2))
        .padding(.horizontal, 16).frame(width: screen.width, height: 26)
        .background(Color.white.opacity(0.55))
    }
}

/// A terminal window with an agent session in it. The text is made up.
private struct Terminal: View {
    let lines: [TermLine]
    let typed: String
    let cursorOn: Bool
    var flash: (Int, Double)?
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 7) {
                    ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) {
                        Circle().fill($0).frame(width: 11, height: 11)
                    }
                    Spacer()
                }
                Text("trail-notes — claude").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(white: 0.3))
            }
            .padding(.horizontal, 11).frame(height: 28).background(Color(white: 0.93))
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                    let lit = flash.flatMap { $0.0 == i ? $0.1 : nil } ?? 0
                    Text(l.text).foregroundStyle(lit > 0 ? Color(red: 1, green: 0.86, blue: 0.3) : color(l.kind))
                        .fontWeight(l.kind == .input ? .semibold : .regular)
                        .background(Color(red: 1, green: 0.84, blue: 0.2).opacity(0.22 * lit).padding(-3))
                }
                if lines.count == 1 {
                    HStack(spacing: 0) {
                        Text("> " + typed).foregroundStyle(.white)
                        Rectangle().fill(.white.opacity(cursorOn ? 0.9 : 0)).frame(width: 7, height: 15)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 13, design: .monospaced))
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(red: 0.11, green: 0.12, blue: 0.15))
        }
        .frame(width: 440, height: 250)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 8)
    }
    private func color(_ k: TermLine.Kind) -> Color {
        switch k {
        case .prompt: Color(red: 0.55, green: 0.8, blue: 1)
        case .input: .white
        case .step: Color(white: 0.85)
        case .dim: Color(white: 0.55)
        case .ok: Color(red: 0.5, green: 0.9, blue: 0.55)
        }
    }
}

/// The agent's own window, brought forward by a click on its row. The text is made up.
private struct AgentWindow: View {
    let session: Session
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 7) {
                    ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) {
                        Circle().fill($0).frame(width: 11, height: 11)
                    }
                    Spacer()
                }
                HStack(spacing: 6) {
                    AgentIcon(app: session.app)
                    Text("\(session.app.name) — \(session.project)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(white: 0.3))
                }
            }
            .padding(.horizontal, 11).frame(height: 30).background(Color(white: 0.95))
            VStack(alignment: .leading, spacing: 12) {
                Text(session.task ?? "")
                    .font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(white: 0.92), in: RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                HStack(alignment: .top, spacing: 8) {
                    AgentIcon(app: session.app)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Added 12 tests for the shopping list export, including empty lists and quantities over 99.")
                            .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                        Label("12 passed", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(StatusBadge.finished)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white)
        }
        .frame(width: 430, height: 250)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
        .environment(\.colorScheme, .light)
    }
}

/// Mint green with white pixel Poké Balls around the laptop, and the laptop itself.
private struct Backdrop: View {
    var laptop = true
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(red: 0.78, green: 0.93, blue: 0.83), Color(red: 0.66, green: 0.88, blue: 0.74)], startPoint: .top, endPoint: .bottom)
            Canvas { g, size in
                let rows = ["....XXXXXX....", "..XXXXXXXXXX..", ".XXXXXXXXXXXX.", ".XXXXXXXXXXXX.", "XXXXX....XXXXX", "XXXX.XXXX.XXXX",
                            "X....X..X....X", "X....X..X....X", "X....XXXX....X", "X............X", ".X..........X.", ".X..........X.",
                            "..XX......XX..", "....XXXXXX...."]
                func ball(_ x: Double, _ y: Double, _ px: Double, _ alpha: Double) {
                    var p = Path()
                    for (r, row) in rows.enumerated() {
                        for (c, ch) in row.enumerated() where ch == "X" { p.addRect(CGRect(x: x + Double(c) * px, y: y + Double(r) * px, width: px, height: px)) }
                    }
                    g.fill(p, with: .color(.white.opacity(alpha)))
                }
                var row = 0
                for y in stride(from: -20.0, to: size.height, by: 120) {
                    for x in stride(from: row % 2 == 0 ? -30.0 : 50.0, to: size.width, by: 160) { ball(x, y, 4, 0.5) }
                    row += 1
                }
            }
            // The laptop: lid, screen, camera, and base.
            if laptop {
            let lid = display.insetBy(dx: -16, dy: -16)
            RoundedRectangle(cornerRadius: 24).fill(Color(red: 0.11, green: 0.12, blue: 0.14))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color(red: 0.55, green: 0.58, blue: 0.64), lineWidth: 2.5))
                .frame(width: lid.width, height: lid.height + 6).offset(x: lid.minX, y: lid.minY)
            Capsule().fill(Color.black).frame(width: 96, height: 10).offset(x: display.midX - 48, y: display.minY - 2)
            let base = CGRect(x: lid.minX - 64, y: lid.maxY + 6, width: lid.width + 128, height: 16)
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 3)
                .fill(LinearGradient(colors: [Color(white: 0.86), Color(white: 0.62)], startPoint: .top, endPoint: .bottom))
                .frame(width: base.width, height: base.height).offset(x: base.minX, y: base.minY)
                .shadow(color: .black.opacity(0.45), radius: 16, y: 10)
            UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6)
                .fill(Color(white: 0.52)).frame(width: 150, height: 6).offset(x: display.midX - 75, y: base.minY)
            }
        }
        .frame(width: frameSize.width, height: frameSize.height, alignment: .topLeading)
    }
}

/// A bright day on the desktop: sky, pixel clouds and hills.
private struct Wallpaper: View {
    let size: CGSize
    var body: some View {
        Canvas { g, size in
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.45, green: 0.74, blue: 0.98), Color(red: 0.78, green: 0.92, blue: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            func cloud(_ x: Double, _ y: Double, _ u: Double) {
                for (dx, dy, w, h) in [(1.0, 0.0, 3.0, 1.0), (0, 1, 6, 1), (-1, 2, 9, 1)] {
                    g.fill(Path(CGRect(x: x + dx * u, y: y + dy * u, width: w * u, height: h * u)), with: .color(.white.opacity(0.92)))
                }
            }
            cloud(560, 70, 12); cloud(820, 130, 9); cloud(120, 360, 10); cloud(640, 230, 7)
            // Stepped edges, like a sprite.
            func hill(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ c: Color) {
                var p = Path()
                for i in stride(from: -rx, to: rx, by: 8) {
                    let h = ry * max(0, 1 - (i * i) / (rx * rx)).squareRoot()
                    p.addRect(CGRect(x: cx + i, y: ((cy - h) / 8).rounded() * 8, width: 8, height: size.height))
                }
                g.fill(p, with: .color(c))
            }
            hill(250, 640, 420, 190, Color(red: 0.56, green: 0.82, blue: 0.45))
            hill(820, 660, 460, 170, Color(red: 0.42, green: 0.73, blue: 0.38))
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The usual pointer, its tip at the top-left corner.
private struct Arrow: Shape {
    func path(in r: CGRect) -> Path {
        let sx = r.width / 13, sy = r.height / 20
        return Path { p in
            for (i, pt) in [(0.0, 0.0), (0, 16.5), (4, 12.8), (6.9, 19.3), (9.6, 18.1), (6.8, 11.8), (12, 11.8)].enumerated() {
                let q = CGPoint(x: r.minX + pt.0 * sx, y: r.minY + pt.1 * sy)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
        }
    }
}
#endif
