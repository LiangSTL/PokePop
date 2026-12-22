import Foundation

public enum Activity: Equatable { case thinking, editing, running, searching }

public enum Mood: Equatable {
    case approval, question, failed, celebrating, working(Activity), done, idle, asleep
}

public enum SessionStatus: Equatable {
    case approval, question, failed, working(Activity), done, idle
}

/// The coding agent a session runs in. Each one is opened in its own app.
public enum AgentApp: String, Equatable, Sendable, CaseIterable {
    case claude, codex, cursor
    /// Agents that run elsewhere and report through the relay. They show what they do; they cannot ask for approvals.
    case muse, grokbot, hermes, openclaw, chatgpt, gemini, manus, poke, hark, instinct, wabi, perplexity, lindy, genspark, copilot, turnstone, other
    /// Set by the pet from the process that sent the event, never by the event itself.
    public static let key = "pokepop_app"
    public var name: String {
        switch self {
        case .claude: "Claude"; case .codex: "Codex"; case .cursor: "Cursor"
        case .muse: "Muse"; case .grokbot: "Grok Bot"; case .chatgpt: "ChatGPT"; case .gemini: "Gemini"
        case .hermes: "Hermes"; case .openclaw: "OpenClaw"; case .manus: "Manus"; case .poke: "Poke"; case .hark: "Hark"
        case .instinct: "Instinct"; case .wabi: "Wabi"; case .perplexity: "Perplexity"; case .lindy: "Lindy"; case .genspark: "Genspark"
        case .copilot: "Copilot"; case .turnstone: "Turnstone"; case .other: "Agent"
        }
    }
    /// Agents that can connect through the relay, as `pokepop connect` names them. Claude here means claude.ai and the Claude apps.
    public static let viaRelay: [AgentApp] = [.muse, .grokbot, .hermes, .openclaw, .chatgpt, .claude, .gemini, .manus, .poke, .hark,
                                              .instinct, .wabi, .perplexity, .lindy, .genspark, .copilot, .turnstone, .other]
    /// Turns the name in a relay link into an agent; anything unknown is shown as a plain agent.
    public init(relayName: String) { self = Self.viaRelay.first { $0.rawValue == relayName } ?? .other }
}

/// What an agent on the relay can say about itself.
public enum RelayStatus: String, Sendable { case working, done, needsYou = "needs_you", failed }

public struct Approval: Identifiable, Equatable {
    public let id: UUID
    public let sessionID: String
    public let project: String
    public let tool: String
    /// The complete thing being approved. Never shorten it here: people decide from this text.
    public let detail: String
    let agent: String?
    public let askedAt: Date
    public var app: AgentApp = .claude
}

public struct Session: Identifiable, Equatable {
    public let id: String
    public var project: String
    public var status: SessionStatus = .idle
    public var helpers: Set<String> = []
    public var turnActive = false
    public var changedAt: Date
    public var lastEventAt: Date
    public var app: AgentApp = .claude
    /// What the person last asked for, in one line, so the list says what was done.
    public var task: String?
}

/// Folds the hook events of every session into the state of one pet.
public struct PetState {
    public static let celebration: TimeInterval = 4
    public static let sleepAfter: TimeInterval = 5 * 60
    /// A killed session never says goodbye, so a silent "working" stops counting eventually.
    public static let staleAfter: TimeInterval = 30 * 60
    public static let forgetAfter: TimeInterval = 12 * 3600
    /// The hook gives up after 590 seconds, but Claude may still be asking.
    static let hookPatience: TimeInterval = 580

    public private(set) var sessions: [String: Session] = [:]
    public private(set) var approvals: [Approval] = []
    private var lastActivity: Date

    public init(now: Date = Date()) { lastActivity = now }

    /// These need a real answer, which allow/deny cannot express.
    static let answerTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// Returns an approval when the event should stay open until the person decides.
    @discardableResult
    public mutating func apply(_ raw: [String: Any], now: Date = Date()) -> Approval? {
        let e = Self.normalized(raw)
        guard let id = e["session_id"] as? String, let name = e["hook_event_name"] as? String else { return nil }
        lastActivity = now
        if name == "SessionEnd" {
            sessions[id] = nil
            approvals.removeAll { $0.sessionID == id }
            return nil
        }
        let cwd = e["cwd"] as? String ?? ""
        var s = sessions[id] ?? Session(id: id, project: "", changedAt: now, lastEventAt: now)
        if s.project.isEmpty { s.project = cwd.isEmpty ? "Untitled" : (cwd as NSString).lastPathComponent }
        // The chat's own name, when the agent has one, says more than the folder it runs in.
        if let title = e["session_title"] as? String, !title.isEmpty { s.project = title }
        if let app = (e[AgentApp.key] as? String).flatMap(AgentApp.init) { s.app = app }
        else if e["cursor_version"] != nil { s.app = .cursor } // so the answer is in a form Cursor reads
        s.lastEventAt = now
        let before = s.status
        let tool = e["tool_name"] as? String ?? ""
        let agent = e["agent_id"] as? String
        var created: Approval?

        switch name {
        case "UserPromptSubmit":
            if let p = e["prompt"] as? String, let t = Self.title(p) { s.task = t }
            s.turnActive = true
            s.status = .working(.thinking)
        case "PreToolUse":
            // A background helper may outlive the turn; it must not wake a finished session.
            if s.turnActive || agent == nil {
                s.turnActive = true
                s.status = Self.answerTools.contains(tool) ? .question : .working(Self.activity(for: tool))
            }
        case "PostToolUse", "PostToolUseFailure", "PermissionDenied":
            // Answered inside Claude: the hook can stay open until the turn ends, so do not wait for it.
            let done = Self.detail(e["tool_input"] as? [String: Any] ?? [:])
            if let i = approvals.firstIndex(where: { $0.sessionID == id && $0.agent == agent && $0.tool == tool && $0.detail == done }) { approvals.remove(at: i) }
            if s.turnActive { s.status = .working(.thinking) } else if s.status == .approval { s.status = .idle }
        case "PostToolBatch":
            // Every tool in the batch has finished or been refused, so nothing from it is still waiting.
            approvals.removeAll { $0.sessionID == id && $0.agent == agent }
            if s.turnActive { s.status = .working(.thinking) } else if s.status == .approval { s.status = .idle }
        case "PermissionRequest":
            if Self.answerTools.contains(tool) {
                s.status = .question
            } else {
                let a = Approval(id: UUID(), sessionID: id, project: s.project, tool: tool,
                                 detail: Self.detail(e["tool_input"] as? [String: Any] ?? [:]), agent: agent, askedAt: now, app: s.app)
                approvals.append(a)
                created = a
                s.status = .approval
            }
        case "SubagentStart": if let agent { s.helpers.insert(agent) }
        case "SubagentStop": if let agent { s.helpers.remove(agent) }
        case "Stop":
            s.turnActive = false
            // A turn that ends by asking the person something is waiting on them, not finished.
            s.status = Self.asks(e["last_assistant_message"] as? String) ? .question : .done
        case "StopFailure": s.turnActive = false; s.status = .failed
        case "Interrupt": s.turnActive = false; s.status = .idle; s.helpers = []
        default: break
        }
        if ["Stop", "StopFailure", "Interrupt", "UserPromptSubmit"].contains(name) {
            approvals.removeAll { $0.sessionID == id }
        }
        // Another tool finishing must not hide a request that is still open.
        if approvals.contains(where: { $0.sessionID == id }) { s.status = .approval }
        if s.status != before { s.changedAt = now }
        sessions[id] = s
        return created
    }

    public enum Resolution { case allowed, denied, deferred, withdrawn }

    /// What the waiting hook prints. Empty means no opinion: the agent goes on as it would without the pet.
    public static func reply(_ how: Resolution, app: AgentApp) -> Data {
        let body: [String: Any]
        switch (app, how) {
        case (.cursor, .allowed): body = ["permission": "allow"]
        case (.cursor, .denied): body = ["permission": "deny", "user_message": "Denied from PokéPop.",
                                         "agent_message": "The user denied this from the desktop pet."]
        case (.cursor, .deferred): body = ["permission": "ask"] // Cursor asks in its own window
        case (_, .allowed): body = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]]
        case (_, .denied): body = ["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                   "decision": ["behavior": "deny", "message": "The user denied this from the desktop pet."]]]
        default: return Data()
        }
        return (try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)) ?? Data()
    }

    /// A report from an agent on the relay. One row per agent; it never earns experience and never asks for approval.
    public mutating func report(_ agent: AgentApp, _ status: RelayStatus, task: String?, now: Date = Date()) {
        let id = Self.relayPrefix + agent.rawValue
        var s = sessions[id] ?? Session(id: id, project: agent.name, changedAt: now, lastEventAt: now)
        s.app = agent
        s.lastEventAt = now
        if let t = task.flatMap(Self.title) { s.task = t }
        let before = s.status
        switch status {
        case .working: s.turnActive = true; s.status = .working(.thinking)
        case .done: s.turnActive = false; s.status = .done
        case .needsYou: s.turnActive = false; s.status = .question
        case .failed: s.turnActive = false; s.status = .failed
        }
        if s.status != before { s.changedAt = now }
        lastActivity = now
        sessions[id] = s
    }

    static let relayPrefix = "relay:"

    public mutating func resolve(_ approvalID: UUID, _ how: Resolution, now: Date = Date()) {
        guard let i = approvals.firstIndex(where: { $0.id == approvalID }) else { return }
        let a = approvals.remove(at: i), sid = a.sessionID
        lastActivity = now
        guard !approvals.contains(where: { $0.sessionID == sid }) else { return }
        let stillAsking = how == .deferred || (how == .withdrawn && now.timeIntervalSince(a.askedAt) >= Self.hookPatience)
        let turnActive = sessions[sid]?.turnActive == true
        sessions[sid]?.status = stillAsking ? .question : turnActive ? .working(.thinking) : .idle
        sessions[sid]?.changedAt = now
    }

    /// Whether a reply ends by asking the person something: a question mark in its last few lines, outside code.
    /// Only the end counts, so a question answered earlier in the reply does not.
    public static func asks(_ reply: String?) -> Bool {
        guard let reply else { return false }
        var inCode = false
        let lines = reply.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> Substring? in
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inCode.toggle(); return nil }
            return inCode ? nil : line
        }
        let tail = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.suffix(4)
        return tail.contains { line in
            line.replacingOccurrences(of: #"`[^`]*`|https?://\S+"#, with: "", options: .regularExpression)
                .contains { $0 == "?" || $0 == "？" }
        }
    }

    /// The person has looked: finished and failed sessions go quiet.
    public mutating func markSeen(_ id: String) {
        guard let s = sessions[id] else { return }
        // An agent on the relay asks in its own app, so opening it is the answer.
        if s.status == .done || s.status == .failed || (s.status == .question && id.hasPrefix(Self.relayPrefix)) { sessions[id]?.status = .idle }
    }

    /// Opening the list reads the news, but someone who needs an answer still needs it.
    public mutating func markAllSeen() {
        for (id, s) in sessions where s.status == .done || s.status == .failed { sessions[id]?.status = .idle }
    }

    /// Sessions that were killed never say goodbye.
    public mutating func forgetOld(now: Date = Date()) {
        for id in old(now: now) { sessions[id] = nil }
    }

    /// Sessions quiet for long enough to forget. Checked first, so a timer can leave the state alone when there are none.
    public func old(now: Date = Date()) -> [String] {
        sessions.compactMap { id, s in
            now.timeIntervalSince(s.lastEventAt) > Self.forgetAfter && !approvals.contains(where: { $0.sessionID == id }) ? id : nil
        }
    }

    public func mood(now: Date = Date()) -> Mood {
        if !approvals.isEmpty { return .approval }
        let all = sessions.values
        if all.contains(where: { $0.status == .question }) { return .question }
        if all.contains(where: { $0.status == .failed }) { return .failed }
        let done = all.filter { $0.status == .done }
        if done.contains(where: { now.timeIntervalSince($0.changedAt) < Self.celebration }) { return .celebrating }
        let busy = working(now: now).max { $0.lastEventAt < $1.lastEventAt }
        if case .working(let a)? = busy?.status { return .working(a) }
        if !done.isEmpty { return .done }
        return now.timeIntervalSince(lastActivity) > Self.sleepAfter ? .asleep : .idle
    }

    public func working(now: Date = Date()) -> [Session] {
        sessions.values.filter {
            if case .working = $0.status { return now.timeIntervalSince($0.lastEventAt) < Self.staleAfter }
            return false
        }
    }

    public func helperCount(now: Date = Date()) -> Int {
        sessions.values.filter { now.timeIntervalSince($0.lastEventAt) < Self.staleAfter }.reduce(0) { $0 + $1.helpers.count }
    }

    /// Most urgent first, then most recent.
    public var ordered: [Session] {
        func rank(_ s: SessionStatus) -> Int {
            switch s { case .approval: 0; case .question: 1; case .failed: 2; case .working: 3; case .done: 4; case .idle: 5 }
        }
        return sessions.values.sorted {
            (rank($0.status), -$0.lastEventAt.timeIntervalSince1970) < (rank($1.status), -$1.lastEventAt.timeIntervalSince1970)
        }
    }

    /// Cursor names its events and fields its own way; this turns them into the names Claude Code and Codex use.
    /// Events from Claude Code and Codex come back unchanged.
    public static func normalized(_ e: [String: Any]) -> [String: Any] {
        guard e["cursor_version"] != nil, let name = e["hook_event_name"] as? String else { return e }
        var out = e
        out["session_id"] = e["conversation_id"] ?? e["session_id"]
        if e["cwd"] == nil, let root = (e["workspace_roots"] as? [String])?.first { out["cwd"] = root }
        switch name {
        case "sessionStart": out["hook_event_name"] = "SessionStart"
        case "sessionEnd": out["hook_event_name"] = "SessionEnd"
        case "beforeSubmitPrompt": out["hook_event_name"] = "UserPromptSubmit"
        case "preToolUse": out["hook_event_name"] = "PreToolUse"
        case "postToolUse": out["hook_event_name"] = "PostToolUse"
        case "postToolUseFailure": out["hook_event_name"] = "PostToolUseFailure"
        case "subagentStart": out["hook_event_name"] = "SubagentStart"
        case "subagentStop": out["hook_event_name"] = "SubagentStop"
        // Cursor asks these before every command and every MCP tool, so the pet decides each one.
        case "beforeShellExecution":
            out["hook_event_name"] = "PermissionRequest"
            out["tool_name"] = "Bash"
            out["tool_input"] = ["command": e["command"] as? String ?? ""]
        case "beforeMCPExecution":
            out["hook_event_name"] = "PermissionRequest"
            out["tool_name"] = "MCP: " + (e["tool_name"] as? String ?? "tool")
            var input: [String: Any]
            if let s = e["tool_input"] as? String, let d = s.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { input = o }
            else if let o = e["tool_input"] as? [String: Any] { input = o }
            else { input = (e["tool_input"] as? String).map { ["input": $0] } ?? [:] }
            if let server = e["url"] ?? e["command"] { input["server"] = server }
            out["tool_input"] = input
        case "stop":
            switch e["status"] as? String {
            case "error": out["hook_event_name"] = "StopFailure"
            case "aborted": out["hook_event_name"] = "Interrupt"
            default: out["hook_event_name"] = "Stop"
            }
        default: out["hook_event_name"] = "Cursor." + name // nothing the pet acts on
        }
        if let id = e["subagent_id"] ?? e["agent_id"] { out["agent_id"] = id }
        return out
    }

    static func activity(for tool: String) -> Activity {
        switch tool {
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch", "StrReplace", "Delete": .editing
        case "Bash", "PowerShell", "Shell": .running
        case "Read", "Grep", "Glob", "WebFetch", "WebSearch", "ToolSearch": .searching
        default: .thinking
        }
    }

    /// Everything the request contains. A command comes first, as itself; any other option is listed under it.
    static func detail(_ input: [String: Any]) -> String {
        var rest = input, parts: [String] = []
        if let c = input["command"] as? String { parts.append(c); rest["command"] = nil }
        if !rest.isEmpty || parts.isEmpty {
            parts.append(rest.isEmpty ? "(No details)" : rest.keys.sorted().map { "\($0): \(text(rest[$0]!))" }.joined(separator: "\n"))
        }
        return visible(parts.joined(separator: "\n\n"))
    }

    private static func text(_ v: Any) -> String {
        if let s = v as? String { return s }
        guard let d = try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]) else { return "(cannot be shown, open Claude to review it)" }
        return String(decoding: d, as: UTF8.self)
    }

    /// Spells out invisible characters, which could make a command look like a different one.
    /// The first line that says something, on one line and short enough for the list.
    static func title(_ prompt: String) -> String? {
        guard let line = prompt.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) else { return nil }
        // Turns an agent starts itself, such as <task-notification>, are not something the person asked for.
        if line.range(of: #"^<[a-z][a-z0-9_-]*>"#, options: .regularExpression) != nil { return nil }
        let one = visible(line.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        return one.count > 90 ? String(one.prefix(89)) + "…" : one
    }

    static func visible(_ s: String) -> String {
        s.unicodeScalars.map { u in
            if u == "\n" || u == "\t" { return String(u) }
            switch u.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse: return "\\u{" + String(u.value, radix: 16) + "}"
            default: return String(u)
            }
        }.joined()
    }
}
