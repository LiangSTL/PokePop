import AppKit
import SwiftUI
import PetCore
import Combine

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// The window holds empty room above the pet for its card. macOS would stop that room at the menu bar,
    /// which kept the pet out of the top half of the screen; `Placement` keeps it on screen instead.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

/// Lets the first click act without bringing the app forward, and the pet be dragged.
final class PetHost: NSHostingView<PetView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: PetModel
    init(companion: Companion, unchosen: Bool = false, incubates: Bool = true) {
        model = PetModel(companion: companion, unchosen: unchosen, incubates: incubates)
    }
    var panel: PetPanel!
    var server: HookServer!
    var timer: Timer?
    private var picker: NSPanel?
    /// Replaced by the self-test, which cannot move the real pointer.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    var savesPosition = true
    private var grab = NSPoint.zero
    private var sleeping: AnyCancellable?
    private var statusMenu: StatusMenu?
    private var relay: RelayInbox?

    func applicationDidFinishLaunching(_ n: Notification) {
        server = HookServer(path: socketPath) { [model] e, c, fromAgent in
            DispatchQueue.main.async { MainActor.assumeIsolated { model.receive(e, c, fromAgent: fromAgent) } }
        }
        do { try server.start() } catch HookServer.Failure.alreadyRunning {
            // Starting it again is also how to wake a sleeping companion early.
            print(wakeRunning() ? "PokéPop is already running, and it is awake and on the desktop now." : "PokéPop is already running."); exit(0)
        } catch {
            FileHandle.standardError.write(Data("PokéPop could not start: \(error)\n".utf8)); exit(1)
        }
        panel = PetPanel(contentRect: .init(origin: .zero, size: PetView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = PetHost(rootView: PetView(model: model))
        if let at = UserDefaults.standard.array(forKey: "position") as? [Double], at.count == 2 {
            panel.setFrameOrigin(.init(x: at[0], y: at[1]))
        } else if let s = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(.init(x: s.maxX - PetView.size.width - 16, y: s.minY + 8))
        }
        settle()
        model.browse = { [weak self] in self?.showPicker() }
        model.onDrag = { [weak self] in self?.drag($0) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settle() }
        }
        if !model.unchosen { panel.orderFrontRegardless() }
        // Off the desktop while hidden, and until a Pokémon is chosen: the egg appears only once there is one.
        sleeping = model.$awayUntil.combineLatest(model.$away, model.$unchosen).map { until, how, unchosen in unchosen || (until != nil && how == .hidden) }
            .removeDuplicates().sink { [weak self] hidden in
                guard let panel = self?.panel else { return }
                if hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
            }
        Cry.enabled = true
        statusMenu = StatusMenu(model: model) { [weak self] in self?.summon() }
        // Self-tests use their own socket and must not collect the person's real reports.
        if PopPaths.override("SOCKET") == nil || PopPaths.override("RELAY_FILE") != nil {
            relay = RelayInbox { [model] agent, status, task, at in model.receiveRelay(agent, status, task: task, at: at) }
            relay?.start()
        }
        timer = .scheduledTimer(withTimeInterval: 0.5, repeats: true) { [model] _ in MainActor.assumeIsolated { model.tick() } }
    }
    /// Wakes it or brings it back, and makes sure it is on a screen the person can see.
    func summon() {
        if model.unchosen { showPicker(); return }
        model.wake()
        panel.orderFrontRegardless()
        settle()
    }

    private func showPicker() {
        if picker == nil {
            let window = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow],
                                 backing: .buffered, defer: false)
            window.title = "Choose a Pokémon"
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            picker = window
        }
        guard let picker else { return }
        picker.contentView = NSHostingView(rootView: CompanionPicker(selected: model.companion) { [weak self] c in
            try self?.model.choose(c)
            self?.picker?.close()
        })
        picker.setContentSize(CompanionPicker.size)
        picker.center()
        NSApp.activate()
        picker.makeKeyAndOrderFront(nil)
    }

    private func drag(_ d: PetModel.Drag) {
        let p = pointer()
        switch d {
        case .began: grab = .init(x: p.x - panel.frame.minX, y: p.y - panel.frame.minY)
        case .moved: panel.setFrameOrigin(.init(x: p.x - grab.x, y: p.y - grab.y))
        case .ended:
            settle()
            let y = panel.frame.minY + (model.cardBelow ? PetView.size.height - 200 : 0) // saved as if the card were above
            if savesPosition { UserDefaults.standard.set([panel.frame.minX, y], forKey: "position") }
        }
    }

    private func settle() {
        let pet = NSPoint(x: panel.frame.midX, y: panel.frame.minY + (model.cardBelow ? PetView.size.height - 100 : 100))
        guard let s = (NSScreen.screens.first { $0.frame.contains(pet) } ?? NSScreen.main)?.visibleFrame else { return }
        let r = Placement.fit(origin: panel.frame.origin, cardBelow: model.cardBelow, screen: s)
        model.cardBelow = r.cardBelow
        panel.setFrameOrigin(r.origin)
    }

    func applicationWillTerminate(_ n: Notification) { model.saveGrowth(); server.stop() }
}

@MainActor func write<V: View>(_ v: V, to path: String) {
    let r = ImageRenderer(content: v); r.scale = 2
    guard let g = r.cgImage, let png = NSBitmapImageRep(cgImage: g).representation(using: .png, properties: [:]),
          (try? png.write(to: URL(fileURLWithPath: path))) != nil else { fail("Could not write \(path)") }
}
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data((m + "\n").utf8)); exit(1) }

extension Companion {
    var description: String {
        let about = Traits.of(self).map { t in
            [t.types.joined(separator: "/"), t.color, t.size, t.category].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return "\(id)  \(name)" + (hasSprite ? "" : " (portrait only)") + (about.map { $0.isEmpty ? "" : "  (\($0))" } ?? "")
    }
}

struct Sheet: View {
    let who: [Companion]
    var body: some View {
        LazyVGrid(columns: Array(repeating: .init(.fixed(272)), count: who.count == 4 ? 2 : 3), spacing: 12) {
            ForEach(who) { c in VStack(spacing: 2) { CreatureView(who: c, mood: .idle, time: 0); Text(c.name).font(.system(size: 16, weight: .semibold)) } }
        }
        .frame(width: who.count == 4 ? 572 : 860).padding(20).background(Color(red: 0.80, green: 0.84, blue: 0.87)).environment(\.colorScheme, .light)
    }
}
struct MoodSheet: View {
    let who: Companion
    let moods: [(String, Mood)] = [("Thinking", .working(.thinking)), ("Editing", .working(.editing)), ("Running", .working(.running)), ("Searching", .working(.searching)),
        ("Needs approval", .approval), ("Needs an answer", .question), ("Error", .failed), ("Celebrating", .celebrating), ("Finished", .done), ("Idle", .idle), ("Asleep", .asleep)]
    var body: some View {
        LazyVGrid(columns: Array(repeating: .init(.fixed(272)), count: 4), spacing: 12) {
            ForEach(moods, id: \.0) { m in VStack(spacing: 2) { CreatureView(who: who, mood: m.1, time: 3.3); Text(m.0).font(.system(size: 14)) } }
        }
        .frame(width: 1130).padding(20).background(Color(red: 0.80, green: 0.84, blue: 0.87)).environment(\.colorScheme, .light)
    }
}

let socketPath = PopPaths.override("SOCKET") ?? PopPaths.socket

let missingLibrary = "Cannot read SpriteCollab at \(Catalog.root.path). Set POKEPOP_SPRITECOLLAB to the folder containing tracker.json."
let usage = """
pokepop                      Put your companion on the desktop
pokepop status               Show what each session is doing
pokepop wake                 Wake a sleeping companion, or bring a hidden one back
pokepop connect cursor       Show Cursor's agent on the companion (disconnect cursor undoes it)
pokepop connect <agent>      Connect an agent in the cloud, such as muse or grokbot (pokepop connect lists them)
pokepop disconnect cloud     Disconnect every cloud agent and delete their mailbox on the relay
pokepop list [--json]        Show every companion; --json adds what each is like
pokepop find "<words>" [--json]
                             Search names in any language, Pokédex numbers, types, colours, shapes,
                             habitats, sizes and categories, for example: find "small pink fairy"
pokepop credits <name>       Show artists, source records and license paths
pokepop choose <name>        Switch companion, even while it is running
pokepop growth               Show the level of every line you have raised
pokepop sheet <file.png> [names...]   Draw companions side by side
pokepop moods <name> <file.png>       Draw every mood of one companion
"""

/// The Poké Ball in the menu bar: the way back to a hidden or sleeping companion.
@MainActor final class StatusMenu: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let model: PetModel
    private let summon: () -> Void

    init(model: PetModel, summon: @escaping () -> Void) {
        self.model = model; self.summon = summon
        // macOS adds a new icon at the far left, where a full menu bar hides it behind the notch.
        // The first time, start near the right instead; after that, wherever the person drags it stays.
        let key = "NSStatusItem Preferred Position PokePop"
        if UserDefaults.standard.object(forKey: key) == nil { UserDefaults.standard.set(160, forKey: key) }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "PokePop"
        super.init()
        item.button?.image = Self.ball
        item.button?.setAccessibilityLabel("PokéPop")
        let menu = NSMenu(); menu.delegate = self; menu.autoenablesItems = false
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if model.unchosen {
            let header = NSMenuItem(title: "No Pokémon yet", action: nil, keyEquivalent: ""); header.isEnabled = false
            menu.addItem(header)
            menu.addItem(.separator())
            menu.addItem(action("Choose a Pokémon…") { [summon] in summon() })
            menu.addItem(.separator())
            menu.addItem(action("Quit PokéPop") { NSApp.terminate(nil) })
            return
        }
        let name = model.companion.name
        let status = model.isHidden ? "\(name) is hidden" : model.isAsleep ? "\(name) is asleep" : "\(name), level \(model.level)"
        let header = NSMenuItem(title: status, action: nil, keyEquivalent: ""); header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        if model.isAway {
            menu.addItem(action(model.isAsleep ? "Wake \(name)" : "Show \(name)") { [summon] in summon() })
        } else {
            menu.addItem(action("Bring \(name) Here") { [summon] in summon() })
        }
        for (title, how) in [("Sleep", PetModel.Away.asleep), ("Hide", .hidden)] {
            let sub = NSMenu()
            sub.addItem(action("For 1 Hour") { [model] in model.goAway(how, for: 3600) })
            sub.addItem(action("Until an Agent Needs You") { [model] in model.goAway(how, for: nil) })
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: ""); parent.submenu = sub
            menu.addItem(parent)
        }
        let mute = action(Cry.muted ? "Turn Sounds On" : "Mute Sounds") { Cry.muted.toggle() }
        menu.addItem(mute)
        menu.addItem(.separator())
        menu.addItem(action("Quit PokéPop") { NSApp.terminate(nil) })
    }

    private var handlers: [ObjectIdentifier: () -> Void] = [:]
    private func action(_ title: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        i.target = self
        handlers[ObjectIdentifier(i)] = run
        return i
    }
    @objc private func choose(_ sender: NSMenuItem) { handlers[ObjectIdentifier(sender)]?() }

    /// A 16-point pixel ball: the top half filled, a band across the middle, and a button in it.
    /// A template image, so macOS colours it for light and dark menu bars.
    static let ball: NSImage = {
        let rows = [
            "....XXXXXX....",
            "..XXXXXXXXXX..",
            ".XXXXXXXXXXXX.",
            ".XXXXXXXXXXXX.",
            "XXXXX....XXXXX",
            "XXXX.XXXX.XXXX",
            "X....X..X....X",
            "X....X..X....X",
            "X....XXXX....X",
            "X............X",
            ".X..........X.",
            ".X..........X.",
            "..XX......XX..",
            "....XXXXXX....",
        ]
        let px: CGFloat = 1, side = CGFloat(rows.count) * px
        let image = NSImage(size: NSSize(width: side + 2, height: side + 2), flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in rows.enumerated() {
                for (x, c) in row.enumerated() where c == "X" {
                    NSRect(x: 1 + CGFloat(x) * px, y: 1 + CGFloat(y) * px, width: px, height: px).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// Cursor has no plugin install command, so PokePop adds its own lines to ~/.cursor/hooks.json and leaves every other line alone.
enum Cursor {
    static let events = ["sessionStart", "sessionEnd", "beforeSubmitPrompt", "preToolUse", "postToolUse", "postToolUseFailure",
                         "subagentStart", "subagentStop", "stop"]
    static let asks = ["beforeShellExecution", "beforeMCPExecution"]
    static var file: URL { URL(fileURLWithPath: NSHomeDirectory() + "/.cursor/hooks.json") }
    static var script: String { PopPaths.home.path + "/marketplace-pokepop/plugin/hooks/send.sh" }
    static func ours(_ h: Any) -> Bool { ((h as? [String: Any])?["command"] as? String)?.contains("pokepop/plugin/hooks/send.sh") == true }

    static func connect(_ on: Bool) {
        var root: [String: Any] = ["version": 1, "hooks": [String: Any]()]
        if let data = try? Data(contentsOf: file) {
            guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                fail("\(file.path) is not valid JSON, so it was left as it is. Fix it, then run this again.")
            }
            root = parsed
            let backup = PopPaths.home.appendingPathComponent("cursor-hooks-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.createDirectory(at: PopPaths.home, withIntermediateDirectories: true)
            try? data.write(to: backup)
        } else if !on { print("Cursor was not connected."); return }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        for (event, list) in hooks {
            let kept = (list as? [Any] ?? []).filter { !ours($0) }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        if on {
            for event in events {
                hooks[event] = (hooks[event] as? [Any] ?? []) + [["command": "\"\(script)\" 1 json", "timeout": 3]]
            }
            // Every command and MCP tool waits for a click on the pet. A missing pet answers at once.
            for event in asks {
                hooks[event] = (hooks[event] as? [Any] ?? []) + [["command": "\"\(script)\" 590 json", "timeout": 600]]
            }
        }
        root["hooks"] = hooks
        if root["version"] == nil { root["version"] = 1 }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: file, options: .atomic)
        } catch { fail("Could not write \(file.path): \(error.localizedDescription)") }
        print(on ? "Connected Cursor. Agent chats you start from now on will show up." : "Disconnected Cursor.")
    }
}

/// Companions with what each is like, for an agent choosing one from a description.
func printJSON(_ list: [Companion]) {
    struct Entry: Encodable { let id, name: String; let hasSprite: Bool; let traits: Traits? }
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try! e.encode(list.map { Entry(id: $0.id, name: $0.name, hasSprite: $0.hasSprite, traits: Traits.of($0)) }), as: UTF8.self))
}

/// Asks the running companion to come back to the desktop.
func wakeRunning() -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    p.arguments = ["-sf", "--max-time", "2", "--unix-socket", socketPath, "-d", "{\"hook_event_name\":\"PokePopWake\"}", "http://pet/wake"]
    p.standardOutput = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

@MainActor func run(_ a: [String]) {
    func who(_ n: String) -> Companion { Catalog.companion(n) ?? { fail("No companion called \(n). Run pokepop list to see them all.") }() }
    if let command = a.first, ["list", "find", "sheet", "moods", "choose", "credits"].contains(command), Catalog.all.isEmpty {
        fail(missingLibrary)
    }
    switch a.first {
    #if DEBUG
    case "preview" where a.count == 2: preview(a[1])
    case "check-art": checkArt()
    #endif
    case "status":
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        // The installer also checks pending requests on pre-rename servers.
        p.arguments = ["-sf", "--max-time", "2", "--unix-socket", socketPath, "-d", "{\"hook_event_name\":\"AgentPetStatus\"}", "http://pet/status"]
        do { try p.run() } catch { fail("Could not run curl.") }
        p.waitUntilExit()
        if p.terminationStatus != 0 { fail("PokéPop is not running. Start it with: pokepop") }
        print()
    case "list" where a.contains("--json"): printJSON(Catalog.all)
    case "list": for c in Catalog.all { print(c.description) }
    case "find" where a.count > 1:
        let json = a.contains("--json"), query = a.dropFirst().filter { $0 != "--json" }.joined(separator: " ")
        let found = Catalog.find(query, limit: json ? 60 : 20)
        if found.isEmpty { fail("Nothing matches \(query). Try fewer words, or another type, colour or size.") }
        if json { printJSON(found) } else { for c in found { print(c.description) } }
    case "credits" where a.count == 2: print(who(a[1]).credits())
    case "choose" where a.count == 2:
        let c = who(a[1])
        do { try Choice.save(c) } catch { fail("Could not save your choice: \(error.localizedDescription)") }
        let l = Line(for: c), g = GrowthStore(createKey: false).read() ?? Growth()
        let levels = Growth.levels(stages: l.stages), stage = g.stage(l.key, stages: l.stages)
        let steps = (1...l.stages).map { i in
            i <= l.path.count ? "\(l.companion(at: i).name) at level \(levels[i])" : "a branch you choose at level \(levels[i])"
        }
        print("\(c.name) is your companion now. Its line: egg, then " + steps.joined(separator: ", then ") + ". It only evolves when you say yes.")
        print(stage == 0 ? "It starts as an egg on the desktop, and hatches after ten minutes once agents have done a little work (level 2)."
                         : "It is \(l.companion(at: stage).name), at level \(g.level(l.key)).")
    case "growth":
        let g = GrowthStore(createKey: false).read() ?? Growth()
        let lines = g.points.keys.sorted().compactMap { Catalog.companion($0).map { Line(for: $0) } }
        if lines.isEmpty { print("Nothing has hatched yet.") }
        for l in lines {
            let stage = g.stage(l.key, stages: l.stages), c = l.companion(at: stage)
            let label = stage == 0 ? "Egg of \(l.companion(at: 1).name)" : c.name
            print("\(label.padding(toLength: 24, withPad: " ", startingAt: 0)) level \(g.level(l.key)), stage \(stage) of \(l.stages), today \(g.earned(l.key)) of \(Growth.dailyCap) points\(g.isReady(l.key, stages: l.stages) ? ", ready to evolve" : "")")
        }
    case "sheet" where a.count > 1:
        let sample = Catalog.featured.isEmpty ? Array(Catalog.all.prefix(12)) : Catalog.featured
        write(Sheet(who: a.count > 2 ? a.dropFirst(2).map(who) : sample), to: a[1])
    case "moods" where a.count == 3:
        // The original developer preview command used the previous default.
        let name = a[1] == "lampsnail" ? "0025" : a[1]
        write(MoodSheet(who: who(name)), to: a[2])
    case "logos" where a.count == 2: LogoSheet.write(to: a[1])
    case "connect" where a.count == 2 && a[1] == "cursor": Cursor.connect(true)
    case "disconnect" where a.count == 2 && a[1] == "cursor": Cursor.connect(false)
    case "connect": Relay.command(Array(a.dropFirst()))
    case "disconnect" where a.count == 2 && a[1] == "cloud":
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var said = ""
        Task.detached { said = await Relay.disconnect(); done.signal() }
        done.wait()
        print(said)
    case "fetch-art" where a.count > 1:
        // Used by the installer, so the first companion shows at once. Others download when first shown.
        for id in a.dropFirst() {
            guard ArtDownload.validID(id) else { fail("Not a SpriteCollab path: \(id)") }
            let done = DispatchSemaphore(value: 0), root = Catalog.root
            nonisolated(unsafe) var ok = false
            Task.detached { ok = await ArtDownload.fetch(id, into: root); done.signal() }
            done.wait()
            if !ok { fail("Could not download the artwork for \(id). Check the connection and try again.") }
        }
    case "wake": if !wakeRunning() { fail("PokéPop is not running. Start it with: pokepop") }
    case "help", "--help", "-h": print(usage)
    default: fail(usage)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let args = Array(CommandLine.arguments.dropFirst())
    #if DEBUG
    let testing = ["selftest", "record-demo"].contains(args.first ?? "") && args.count == 2
    #else
    let testing = false
    #endif
    if testing && !PopPaths.isTestSocket(socketPath) {
        fail("Use a separate POKEPOP_SOCKET for \(args[0]).")
    }
    if !args.isEmpty && !testing { run(args); exit(0) }
    if !testing, let previous = UserDefaults.standard.persistentDomain(forName: "AgentPet") {
        for key in ["position", "dialogueSkin"] where UserDefaults.standard.object(forKey: key) == nil {
            if let value = previous[key] { UserDefaults.standard.set(value, forKey: key) }
        }
    }
    app.setActivationPolicy(.accessory)
    guard let chosen = Choice.load() else { print(missingLibrary); exit(0) }
    // Until someone chooses, it runs off the desktop and shows nothing; the agent or the menu bar does the choosing.
    let unchosen = !testing && Choice.saved() == nil
    // Artwork that is not on this Mac yet downloads the first time it is shown, so a new choice never stops it starting.
    let d = AppDelegate(companion: chosen, unchosen: unchosen, incubates: !testing)
    app.delegate = d
    #if DEBUG
    if testing { Task { args[0] == "selftest" ? await selfTest(d, out: args[1]) : await recordDemo(d, out: args[1]) } }
    #endif
    withExtendedLifetime(d) { app.run() }
}
