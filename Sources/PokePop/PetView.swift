import SwiftUI
import PetCore

@MainActor final class PetModel: ObservableObject {
    @Published var state = PetState()
    @Published var listOpen = false
    /// What the person chose. Experience decides which stage of its line is on the desktop.
    @Published private(set) var chosen: Companion
    @Published private(set) var line: Line
    @Published private(set) var growth: Growth
    /// Nobody has chosen a Pokémon yet, so nothing is on the desktop and no egg has been laid.
    @Published private(set) var unchosen: Bool
    /// The egg on the desktop, so the moment it hatches is noticed even when no event caused it.
    private var egg: Companion?
    /// False in the self-test and the demo, which grow an egg through weeks of work in seconds.
    private let incubates: Bool
    /// The moment an egg hatched or a stage became the next, shown until the person closes it.
    @Published var evolution: Evolution?
    @Published var cheerUntil = Date.distantPast
    /// Said once in the session list, for example when the saved progress had been edited.
    @Published var notice: String?
    /// Nothing is happening, so the companion can move at a few frames a second.
    @Published var resting = true
    @Published var cardBelow = false
    /// Hidden takes it off the desktop; asleep keeps it there, sleeping in place.
    enum Away { case hidden, asleep }
    @Published private(set) var away: Away = .hidden
    /// While set, it is hidden or asleep. `distantFuture` means until an agent next needs the person.
    @Published private(set) var awayUntil: Date?
    var isAway: Bool { awayUntil != nil }
    var isHidden: Bool { awayUntil != nil && away == .hidden }
    var isAsleep: Bool { awayUntil != nil && away == .asleep }
    enum Drag { case began, moved, ended }
    var browse: () -> Void = {}
    var onDrag: (Drag) -> Void = { _ in }
    var waiting: [UUID: HookServer.Connection] = [:]
    private let store: GrowthStore
    private var unsaved = false, savedAt = Date()
    /// Requests that a real agent sent; answering only these earns points.
    private var fromAgent: Set<UUID> = []

    struct Evolution: Equatable { let from: Companion; let to: Companion; let at: Date }
    static let evolving: TimeInterval = 3.2

    init(companion: Companion, unchosen: Bool = false, incubates: Bool = true,
         store: GrowthStore = GrowthStore(persists: PopPaths.override("SOCKET") == nil)) {
        chosen = companion
        line = Line(for: companion)
        self.unchosen = unchosen
        self.incubates = incubates
        self.store = store
        let first = Choice.saved().map { Line(for: $0) }
        growth = store.load { first.map { Growth(line: $0.key, keepingStage: $0.chosenStage, of: $0.stages) } ?? Growth() }
        if !unchosen, growth.picked[line.key] == nil { growth.pick(chosen.id, for: line.key, now: incubates ? Date() : .distantPast) }
        if store.restored { notice = "The saved progress had been changed, so the last good copy is back." }
        store.save(growth)
        egg = companion.isEgg ? companion : nil
    }

    var stage: Int { growth.stage(line.key, stages: line.stages) }
    var companion: Companion { line.companion(at: stage) }
    var level: Int { growth.level(line.key) }
    /// Species it could become now, when the person has to pick one.
    var branches: [Companion] { line.branches(at: stage).compactMap { Catalog.companion(String(format: "%04d", $0)) } }
    /// It could evolve and is waiting for the person to say yes.
    var ready: Bool { growth.isReady(line.key, stages: line.stages) }
    /// What it would become, or nil when the person has to choose a branch.
    var next: Companion? { line.path.count > stage ? line.companion(at: stage + 1) : nil }
    /// The level at which the person said not now; asked again at the next level.
    @Published var askLater: Int?
    var asksToEvolve: Bool { ready && askLater != level }

    func receive(_ event: [String: Any], _ c: HookServer.Connection, fromAgent agent: Bool = false) {
        var e = event
        if let path = e["transcript_path"] as? String, let title = ChatTitle.read(path) { e["session_title"] = title }
        if let name = e["hook_event_name"] as? String, ["PokePopStatus", "AgentPetStatus"].contains(name) { c.respond(report()); return }
        if let name = e["hook_event_name"] as? String, name == "PokePopWake" { wake(); c.respond(); return }
        if agent, !unchosen { grow { $0.record(e, for: line.key) } }
        let asking = Set(state.ordered.filter { $0.status == .question }.map(\.id))
        let was = Dictionary(uniqueKeysWithValues: state.ordered.map { ($0.id, $0.status) })
        let applied = state.apply(e)
        // With nothing on the desktop to click, the agent asks in its own window at once.
        if unchosen, let a = applied { c.respond(); state.resolve(a.id, .withdrawn); prune(); return }
        if let until = awayUntil {
            let newQuestion = state.ordered.contains { $0.status == .question && !asking.contains($0.id) }
            if until == .distantFuture, applied != nil || newQuestion {
                wake()
            } else if let a = applied {
                // Away for a while: hand the request straight back so the agent asks in its own window.
                c.respond(); state.resolve(a.id, .withdrawn); prune(); return
            }
        }
        announce(since: was)
        if let a = applied {
            waiting[a.id] = c
            if agent { fromAgent.insert(a.id) }
        } else { c.respond() }
        prune()
    }

    /// A report from an agent in the cloud. It never earns experience: anyone with the link could send one.
    func receiveRelay(_ agent: AgentApp, _ status: RelayStatus, task: String?, at: Date = Date()) {
        let was = Dictionary(uniqueKeysWithValues: state.ordered.map { ($0.id, $0.status) })
        state.report(agent, status, task: task, now: at)
        if status == .needsYou, awayUntil == .distantFuture { wake() }
        // Reports collected late, for example after the Mac was asleep, are old news.
        if Date().timeIntervalSince(at) < 60 { announce(since: was) }
    }

    /// Applies a change to the experience and shows what it did.
    func grow(_ change: (inout Growth) -> Int) {
        let before = companion, oldLevel = level
        let gained = change(&growth)
        unsaved = true
        let after = companion
        egg = after.isEgg ? after : nil
        if after != before, !after.isEgg {
            evolution = Evolution(from: before, to: after, at: Date())
            cry(.evolved)
        } else if gained > 0, level > oldLevel {
            cheerUntil = Date().addingTimeInterval(3)
            cry(.levelUp)
        }
    }

    /// A session that has just come to need the person, or has just finished, is worth a cry.
    private func announce(since was: [String: SessionStatus]) {
        let changed = state.ordered.filter { was[$0.id] != $0.status }
        if changed.contains(where: { $0.status.needsYou }) { cry(.needsYou) }
        else if changed.contains(where: { $0.status == .done }) { cry(.finished) }
    }

    /// A double-click: it hops and cries, whatever the sound settings say, because the person asked.
    func callOut() {
        cheerUntil = Date().addingTimeInterval(1.2)
        Cry.play(companion, for: nil)
    }

    /// Never while it is asleep or hidden: being woken for an agent comes first, then the cry.
    func cry(_ moment: Cry.Moment) {
        guard awayUntil == nil, !unchosen else { return }
        Cry.play(companion, for: moment)
    }

    func choose(_ c: Companion) throws {
        try Choice.save(c)
        set(c)
    }

    private func set(_ c: Companion) {
        chosen = c
        line = Line(for: c)
        evolution = nil
        unchosen = false
        if growth.picked[line.key] != c.id { growth.pick(c.id, for: line.key, now: incubates ? Date() : .distantPast); unsaved = true }
        egg = companion.isEgg ? companion : nil
    }

    /// Every Pokémon this person has, as each looks now, the one on the desktop included.
    var mine: [(line: Line, now: Companion, level: Int)] {
        let keys = growth.lines.contains(line.key) ? growth.lines : [line.key] + growth.lines
        return keys.compactMap { key in
            guard let c = Catalog.companion(growth.picked[key] ?? key) else { return nil }
            let l = key == line.key ? line : Line(for: c)
            return (l, l.companion(at: growth.stage(l.key, stages: l.stages)), growth.level(l.key))
        }
    }

    /// Bring back one of this person's Pokémon, as it was.
    func switchTo(_ l: Line) { try? choose(l.chosen) }

    /// The person said yes. For a line that splits, `branch` is the way they chose.
    func evolve(into branch: Companion? = nil) {
        guard ready else { return }
        let before = companion
        if let branch {
            try? Choice.save(branch)
            set(branch)
        }
        growth.agree(line.key, stages: line.stages)
        unsaved = true
        askLater = nil
        if companion != before { evolution = Evolution(from: before, to: companion, at: Date()); cry(.evolved) }
        egg = companion.isEgg ? companion : nil
    }

    func saveGrowth() {
        guard unsaved else { return }
        store.save(growth)
        unsaved = false; savedAt = Date()
    }

    /// `seconds` nil means until an agent needs the person.
    func goAway(_ how: Away, for seconds: TimeInterval?) {
        away = how
        awayUntil = seconds.map { Date().addingTimeInterval($0) } ?? .distantFuture
        listOpen = false
    }
    func wake() { if awayUntil != nil { awayUntil = nil } }

    func toggleList() {
        if evolution != nil { evolution = nil; return }
        if listOpen { state.markAllSeen(); notice = nil } // they have read it, so old news can go
        listOpen.toggle()
    }

    private func report() -> Data {
        let lines = state.ordered.map { "\($0.project.padding(toLength: 28, withPad: " ", startingAt: 0)) \($0.status.label)" }
        let nap = awayUntil.map { (away == .hidden ? "Hidden" : "Asleep") + ($0 == .distantFuture ? " until an agent needs you." : " until \($0.formatted(date: .omitted, time: .shortened)).") }
        return Data(([growthLine] + (nap.map { [$0] } ?? []) + [""] + (lines.isEmpty ? ["No sessions yet"] : lines)).joined(separator: "\n").utf8)
    }

    var growthLine: String {
        if unchosen { return "No Pokémon chosen yet. Choose one with: pokepop choose <name>" }
        let next = "\(companion.name), level \(level). \(growth.toNextLevel(line.key).needed) points to level \(level + 1)."
        guard let left = hatchesIn else { return next }
        return next + (level >= 2 ? " It hatches in \(left) min." : " It hatches at level 2, in \(left) min at the earliest.")
    }
    /// Minutes until this egg may hatch, or nil when time no longer holds it back.
    var hatchesIn: Int? {
        guard companion.isEgg, let at = growth.hatchesAt(line.key), at > Date() else { return nil }
        return Int((at.timeIntervalSinceNow / 60).rounded(.up))
    }

    func tick() {
        if let until = awayUntil, Date() >= until { wake() }
        prune()
        // Touching `state` redraws the whole window, so only when something is actually forgotten.
        if !state.old().isEmpty { state.forgetOld() }
        if let c = Choice.saved(), unchosen || c != chosen { set(c) }
        // An egg that reached its level early hatches the moment its ten minutes are up.
        if let e = egg, !companion.isEgg {
            egg = nil
            evolution = Evolution(from: e, to: companion, at: Date())
            cry(.evolved)
        }
        if unsaved, Date().timeIntervalSince(savedAt) > 30 { saveGrowth() }
        let evolving = evolution.map { Date().timeIntervalSince($0.at) < Self.evolving } ?? false
        let quiet = switch state.mood() { case .idle, .asleep, .done, .failed: true; default: false }
        let calm = (quiet || isAsleep) && !evolving && Date() > cheerUntil
        if calm != resting { resting = calm }
    }

    /// Let go of requests that were answered elsewhere.
    func prune() {
        for (id, c) in waiting {
            if !state.approvals.contains(where: { $0.id == id }) { c.respond(); waiting[id] = nil; fromAgent.remove(id) }
            else if c.callerIsGone() { c.respond(); waiting[id] = nil; state.resolve(id, .withdrawn) }
        }
    }

    func decide(_ a: Approval, _ how: PetState.Resolution) {
        waiting.removeValue(forKey: a.id)?.respond(PetState.reply(how, app: a.app))
        state.resolve(a.id, how)
        if fromAgent.remove(a.id) != nil, how == .allowed || how == .denied { grow { $0.answered(for: line.key) } }
        if how == .deferred { openAgent(a.app, needsInput: true) }
    }

    #if DEBUG
    /// Set by the demo recording, which shows where a click on a row goes instead of opening the agent on this Mac.
    /// The row is left unseen, so it stays in the list on camera.
    var demoOpen: ((Session) -> Void)?
    #endif

    func open(_ s: Session) {
        #if DEBUG
        if let show = demoOpen { show(s); return }
        #endif
        if s.app == .claude, let host = s.hostID, let url = URL(string: "claude://code/continue?session=\(host)") {
            NSWorkspace.shared.open(url)
        } else {
            openAgent(s.app, needsInput: s.status == .approval || s.status == .question)
        }
        state.markSeen(s.id)
    }

    private func openAgent(_ app: AgentApp, needsInput: Bool) {
        switch app {
        case .claude: NSWorkspace.shared.open(URL(string: needsInput ? "claude://code/needs-input" : "file:///Applications/Claude.app")!)
        default:
            // Codex lives in the ChatGPT app. A request from a terminal is also waiting in that terminal.
            if let url = app.installedApp ?? app.website { NSWorkspace.shared.open(url) }
        }
    }
}

extension SessionStatus {
    var label: String {
        switch self {
        case .approval: "Needs approval"
        case .question: "Needs an answer"
        case .failed: "Stopped on error"
        case .working(.thinking): "Thinking"
        case .working(.editing): "Editing files"
        case .working(.running): "Running a command"
        case .working(.searching): "Looking things up"
        case .done: "Finished"
        case .idle: "Idle"
        }
    }
    var needsYou: Bool { self == .approval || self == .question || self == .failed }
}

struct PetView: View {
    static let size = Placement.window
    @ObservedObject var model: PetModel
    @AppStorage("dialogueSkin") private var skin = DialogueSkin.white
    /// Bumped when a sound setting changes, so the menu shows the new checkmarks.
    @State private var sounds = 0
    var frozenAt: Double?
    var now: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if model.cardBelow { pet; card; Spacer(minLength: 0) } else {
                Spacer(minLength: 0)
                // A small companion leaves empty space at the top of its frame; the card moves down into it.
                card.padding(.bottom, -max(0, CreatureView.height - CreatureView.top(of: model.companion) - 14)).zIndex(1)
                pet
            }
        }
        .environment(\.dialogueSkin, skin)
        .environment(\.cardAbovePet, !model.cardBelow)
        .padding(12)
        .frame(width: Self.size.width, height: Self.size.height, alignment: model.cardBelow ? .topTrailing : .bottomTrailing)
    }

    @State private var dragging = false
    private var press: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                if !dragging, hypot(v.translation.width, v.translation.height) > 4 { dragging = true; model.onDrag(.began) }
                if dragging { model.onDrag(.moved) }
            }
            .onEnded { _ in
                if dragging { dragging = false; model.onDrag(.ended) }
                else if model.isAsleep { model.wake() }
                else if clicks >= 2 { model.toggleList(); model.callOut() } // the first click opened or closed the list; put it back
                else { model.toggleList() }
            }
    }

    /// The click count of the mouse event that ended the press. Asked of any other kind of event, AppKit throws,
    /// and the throw tears through Swift code, so anything that is not a mouse click counts as one click.
    private var clicks: Int {
        guard let e = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(e.type) else { return 1 }
        return e.clickCount
    }

    @ViewBuilder private var card: some View {
            if let a = model.state.approvals.first {
                ApprovalCard(approval: a, more: model.state.approvals.count - 1, frozen: frozenAt != nil) { model.decide(a, $0) }.id(a.id)
            } else if let e = model.evolution {
                EvolutionCard(evolution: e, model: model, frozen: frozenAt != nil)
            } else if model.asksToEvolve {
                ReadyCard(model: model, frozen: frozenAt != nil)
            } else if model.listOpen {
                SessionList(speaker: "Lv. \(model.level)", sessions: model.state.ordered, open: model.open, header: GrowthHeader(model: model), frozen: frozenAt != nil)
            }
    }

    @State private var started = Date()
    private var pet: some View {
            TimelineView(.animation(minimumInterval: model.resting ? 1.0 / 10 : 1.0 / 30, paused: reduceMotion || frozenAt != nil)) { tl in
                let date = now ?? tl.date
                let look = Self.evolving(model.evolution, at: date, reduceMotion: reduceMotion)
                // Asleep, it stays in place and only breathes, whatever the agents are doing.
                CreatureView(who: look?.who ?? model.companion,
                             mood: model.isAsleep ? .asleep : date < model.cheerUntil ? .celebrating : model.state.mood(now: date),
                             time: frozenAt ?? max(0, tl.date.timeIntervalSince(started)), still: reduceMotion)
                    .brightness(look?.glow ?? 0)
            }
            .onChange(of: model.state.mood()) { started = Date() }
            .onChange(of: model.isAsleep) { started = Date() }
            .onChange(of: model.companion.id) { started = Date() }
            .contentShape(Rectangle())
            .gesture(press)
            .contextMenu {
                Menu("My Pokémon") {
                    ForEach(model.mine, id: \.line.key) { m in
                        let name = m.now.isEgg ? "Egg of \(m.line.companion(at: 1).name)" : m.now.name
                        Button { model.switchTo(m.line) } label: {
                            if m.line.key == model.line.key { Label("\(name), level \(m.level)", systemImage: "checkmark") }
                            else { Text("\(name), level \(m.level)") }
                        }
                    }
                }
                Button("Hatch a New Pokémon…", action: model.browse)
                Menu("Dialogue Skin") {
                    ForEach(DialogueSkin.allCases, id: \.self) { option in
                        Button {
                            skin = option
                            if model.state.approvals.isEmpty { model.listOpen = true }
                        } label: {
                            if skin == option { Label(option.rawValue, systemImage: "checkmark") }
                            else { Text(option.rawValue) }
                        }
                    }
                }
                if model.ready {
                    Button("Evolve \(model.companion.name)…") { model.askLater = nil }
                }
                Menu("Sounds") {
                    Button { Cry.muted.toggle(); sounds += 1 } label: {
                        if Cry.muted { Label("Mute All", systemImage: "checkmark") } else { Text("Mute All") }
                    }
                    Divider()
                    ForEach(Cry.Moment.allCases, id: \.self) { m in
                        Button { Cry.set(m, !Cry.isOn(m)); sounds += 1 } label: {
                            if Cry.isOn(m) { Label(m.title, systemImage: "checkmark") } else { Text(m.title) }
                        }.disabled(Cry.muted)
                    }
                }.id(sounds)
                Divider()
                Menu("Sleep") {
                    Button("For 1 Hour") { model.goAway(.asleep, for: 3600) }
                    Button("Until an Agent Needs You") { model.goAway(.asleep, for: nil) }
                }
                Menu("Hide") {
                    Button("For 1 Hour") { model.goAway(.hidden, for: 3600) }
                    Button("Until an Agent Needs You") { model.goAway(.hidden, for: nil) }
                }
                Button("Quit PokéPop") { NSApp.terminate(nil) }
            }
            .accessibilityLabel("\(model.companion.name), level \(model.level), \(model.state.ordered.first?.status.label ?? "Idle")")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.toggleList() }
    }

    /// The old and new look flicker faster and faster in white light, then the new one settles.
    static func evolving(_ e: PetModel.Evolution?, at date: Date, reduceMotion: Bool) -> (who: Companion, glow: Double)? {
        guard let e, !reduceMotion else { return nil }
        let k = date.timeIntervalSince(e.at)
        switch k {
        case ..<0.5: return (e.from, k / 0.5 * 0.5)
        case ..<2.6: return (sin(pow(k, 2.2) * 5) > 0 ? e.to : e.from, 0.75)
        case ..<PetModel.evolving: return (e.to, 0.75 * (PetModel.evolving - k) / (PetModel.evolving - 2.6))
        default: return nil
        }
    }
}

struct ApprovalCard: View {
    let approval: Approval
    let more: Int
    var frozen = false
    let decide: (PetState.Resolution) -> Void
    /// The card can appear under a moving pointer, so it ignores clicks for a moment.
    @State private var ready = false

    private var ask: String {
        switch approval.tool {
        case "Bash": "Wants to run a command"
        case "Edit", "Write", "MultiEdit", "NotebookEdit": "Wants to change a file"
        case "WebFetch": "Wants to open a web page"
        default: approval.tool.count > 18 ? "Wants to use a tool" : "Wants to use \(approval.tool)"
        }
    }
    private var detail: some View {
        let fullText = approval.tool.count > 18 ? approval.tool + "\n\n" + approval.detail : approval.detail
        return Text(verbatim: fullText).font(.system(size: 12, design: .monospaced))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
    }

    var body: some View {
        Card(speaker: approval.app.name) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(ask).font(Dialogue.title(16)).layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(more > 0 ? "\(approval.project) +\(more)" : approval.project)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Group {
                    if frozen { detail }
                    else {
                        ScrollView { detail.textSelection(.enabled).contentShape(Rectangle()) }
                            .frame(maxHeight: 108).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .overlay(alignment: .leading) { Rectangle().fill(Color.blue.opacity(0.24)).frame(width: 1) }
                HStack(spacing: 5) {
                    MenuChoice(title: "Allow once", primary: true) { answer(.allowed) }.frame(width: 96)
                    MenuChoice(title: "Deny") { answer(.denied) }.frame(width: 62)
                    MenuChoice(title: "Open \(approval.app.name)") { answer(.deferred) }
                }
                .disabled(!ready && !frozen).allowsHitTesting(ready && !frozen).opacity(ready || frozen ? 1 : 0.5)
            }
        }
        .task { try? await Task.sleep(for: .seconds(0.7)); ready = true }
    }

    private func answer(_ resolution: PetState.Resolution) {
        guard ready, !frozen else { return }
        decide(resolution)
    }
}

struct SessionList<Header: View>: View {
    let speaker: String
    let sessions: [Session]
    let open: (Session) -> Void
    let header: Header
    /// Drawn as a picture: a ScrollView draws nothing there, so the rows are laid out directly.
    var frozen = false
    var body: some View {
        Card(width: sessions.isEmpty ? 242 : 284, speaker: speaker) {
            VStack(alignment: .leading, spacing: 8) {
                header
                if !sessions.isEmpty {
                    Rectangle().fill(Color.blue.opacity(0.15)).frame(height: 1)
                    if frozen { rows } else {
                        // The card's backdrop lets the mouse through, so give the gaps between rows a shape, or scrolling works only over a row.
                        ScrollView { rows.contentShape(Rectangle()) }.frame(maxHeight: 176).fixedSize(horizontal: false, vertical: true)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
    }
}

extension SessionList {
    /// What needs looking at comes first; idle sessions fold into one line, so the list rarely needs scrolling.
    private var rows: some View {
        let busy = sessions.filter { $0.status != .idle }
        let idle = sessions.filter { $0.status == .idle }
        return VStack(spacing: 4) {
            ForEach(busy) { row($0) }
            if !idle.isEmpty {
                if busy.isEmpty { ForEach(idle) { row($0) } } else { IdleGroup(idle: idle, row: row) }
            }
        }
    }

    private func row(_ s: Session) -> some View {
        Button { open(s) } label: { SessionRow(session: s) }.buttonStyle(RowStyle())
    }
}

/// A row that answers the mouse: a soft fill under the pointer, a deeper one while pressed, and the hand cursor.
struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { RowBody(configuration: configuration) }

    private struct RowBody: View {
        let configuration: Configuration
        @State private var hovered = false
        var body: some View {
            configuration.label
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.10 : hovered ? 0.05 : 0)))
                .padding(.horizontal, -6)
                .animation(.easeOut(duration: 0.12), value: hovered)
                .onHover { inside in
                    hovered = inside
                    if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
                .onDisappear { if hovered { NSCursor.pop() } }
        }
    }
}

/// Idle sessions, folded into one line that opens on a click.
struct IdleGroup<Row: View>: View {
    let idle: [Session]
    let row: (Session) -> Row
    @State private var open = false
    var body: some View {
        VStack(spacing: 4) {
            Button { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text("\(idle.count) idle").font(.caption)
                    if !open {
                        Text(idle.map(\.project).joined(separator: ", ")).font(.caption)
                            .foregroundStyle(.tertiary).lineLimit(1).truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary).padding(.vertical, 3).contentShape(Rectangle())
            }
            .buttonStyle(RowStyle())
            .accessibilityLabel(open ? "Hide \(idle.count) idle sessions" : "Show \(idle.count) idle sessions")
            if open { ForEach(idle) { row($0) } }
        }
    }
}

/// One session: which agent, the project, how it is going, and what it was asked to do.
struct SessionRow: View {
    let session: Session
    var body: some View {
        let s = session
        HStack(alignment: .top, spacing: 8) {
            AgentIcon(app: s.app).padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(s.project).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    StatusBadge(status: s.status)
                }
                if let task = s.task {
                    Text(task).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
        }
        .padding(.vertical, 3).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The state of one session. Work in progress stays quiet; what needs the person is loud, and finished work is green.
struct StatusBadge: View {
    let status: SessionStatus
    static let attention = Color(red: 0.89, green: 0.21, blue: 0.05)   // Poké Ball red
    static let finished = Color(red: 0.10, green: 0.56, blue: 0.29)
    var body: some View {
        switch status {
        case .approval, .question:
            pill(symbol: "hand.raised.fill", text: .white, fill: Self.attention)
        case .failed:
            pill(symbol: "exclamationmark.triangle.fill", text: Self.attention, fill: Self.attention.opacity(0.12))
        case .done:
            pill(symbol: "checkmark", text: Self.finished, fill: Self.finished.opacity(0.12))
        case .working:
            HStack(spacing: 4) {
                Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                Text(status.label).font(.caption).foregroundStyle(.secondary)
            }.fixedSize()
        case .idle:
            Text(status.label).font(.caption).foregroundStyle(.tertiary)
        }
    }
    private func pill(symbol: String, text: Color, fill: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            Text(status.label).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(text)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(fill, in: Capsule())
        .fixedSize()
    }
}

/// Level and experience, at the top of the session list.
struct GrowthHeader: View {
    @Environment(\.dialogueSkin) private var skin
    @ObservedObject var model: PetModel
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.companion.name).font(Dialogue.title(17)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                if !skin.hasNameplate { Text("Lv. \(model.level)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            Text(hint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let n = model.notice { Text(n).font(.caption).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var hint: String {
        if model.ready { return "Ready to evolve · Right-click to choose" }
        if model.growth.isResting(model.line.key) { return "Daily XP limit reached" }
        let needed = model.growth.toNextLevel(model.line.key).needed
        let progress = "\(needed) XP to next level"
        guard model.stage < model.line.stages else { return progress }
        let level = Growth.levels(stages: model.line.stages)[model.stage + 1]
        if model.stage == 0, let minutes = model.hatchesIn {
            return model.level >= level ? "Hatches in \(minutes) min" : "\(needed) XP and \(minutes) min to hatch"
        }
        return progress + (model.stage == 0 ? " · Hatch at Lv. \(level)" : " · Evolve at Lv. \(level)")
    }
}

struct EvolutionCard: View {
    let evolution: PetModel.Evolution
    @ObservedObject var model: PetModel
    var frozen = false
    @State private var ready = false

    var body: some View {
        Card(speaker: evolution.to.name) {
            HStack(alignment: .firstTextBaseline) {
                Text(evolution.from.isEgg ? "\(evolution.to.name) hatched!" : "\(evolution.from.name) evolved into \(evolution.to.name)!")
                    .font(Dialogue.title(16)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                MenuChoice(title: "OK", primary: true) { model.evolution = nil }
                    .frame(width: 46).disabled(!ready && !frozen).opacity(ready || frozen ? 1 : 0.5)
            }
        }
        // Waits for the animation, so a click meant for the pet does not land on a button.
        .task { try? await Task.sleep(for: .seconds(PetModel.evolving)); ready = true }
    }
}

/// Evolving only happens when the person says yes. A line that splits, like Eevee's, also asks which way.
struct ReadyCard: View {
    @ObservedObject var model: PetModel
    var frozen = false
    @State private var ready = false
    var body: some View {
        let from = model.companion, options = model.branches
        Card(speaker: from.name) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.next.map { "Evolve \(from.name) into \($0.name)?" } ?? "Choose an evolution for \(from.name)")
                    .font(Dialogue.title(16)).fixedSize(horizontal: false, vertical: true)
                if model.next == nil {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            ForEach(options) { c in
                                MenuChoice(title: c.name) { model.evolve(into: c) }
                            }
                        }.contentShape(Rectangle())
                    }.frame(maxHeight: 104).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if model.next != nil {
                        MenuChoice(title: "Evolve", primary: true) { model.evolve() }
                    }
                    MenuChoice(title: "Not now") { model.askLater = model.level }
                }
            }
            .disabled(!ready && !frozen).allowsHitTesting(ready).opacity(ready || frozen ? 1 : 0.5)
        }
        .task { try? await Task.sleep(for: .seconds(0.7)); ready = true }
    }
}
