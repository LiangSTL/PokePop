import Foundation
import PetCore

/// Agents that run in the cloud cannot reach the socket on this Mac, so they report to a relay over MCP
/// and the pet collects their reports. The pet only ever reads from the relay; nothing there can reach this Mac.
enum Relay {
    static let defaultURL = "https://liang-song.com/pokepop"

    struct Config: Codable, Equatable {
        var relay: String
        var mailbox: String
        var readToken: String
        var sendToken: String
    }

    static var file: URL {
        PopPaths.override("RELAY_FILE").map { URL(fileURLWithPath: $0) } ?? PopPaths.home.appendingPathComponent("relay.json")
    }

    static func load() -> Config? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: d)
    }

    static func save(_ c: Config) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(c).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// The address an agent adds as an MCP server. It can only post reports; it cannot read them.
    static func link(_ c: Config, for agent: AgentApp) -> String { "\(c.relay)/mcp/\(c.sendToken)/\(agent.rawValue)" }

    /// Agents that add the link themselves when asked in chat. The others need it pasted into their settings first.
    static func setsItselfUp(_ agent: AgentApp) -> Bool { ![.chatgpt, .claude, .gemini, .perplexity].contains(agent) }

    /// The standing rule, for agents that keep instructions for every chat in their settings.
    static let instructions = "Whenever you work on something for me, call PokéPop's report_status: \"working\" with the task in a few words " +
        "when you start, \"done\" when you finish, \"needs_you\" when you are waiting for me, and \"failed\" if you can't finish."

    /// Agents whose memory does not carry a connector into new chats, so the rule also goes into their settings.
    static func keepsInstructions(_ agent: AgentApp) -> Bool { [.chatgpt, .claude].contains(agent) }

    /// What the person sends the agent once, so it reports from then on without being reminded.
    static func message(for agent: AgentApp, link: String) -> String {
        // Agents that connect themselves often cannot run an MCP handshake, so they get one call they can copy.
        let add = setsItselfUp(agent)
            ? "Connect PokéPop, my desktop companion, as an MCP server (no sign-in): \(link)\n" +
              "It is stateless, so one JSON POST works: " +
              #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"report_status","arguments":{"status":"done","task":"Connected to PokéPop"}}}"# + "\n"
            : ""
        // The rule itself is in their settings, so the message only checks the connection.
        if keepsInstructions(agent) { return "Call PokéPop's report_status now with \"done\" and \"Connected to PokéPop\"." }
        return add +
            "From now on, call PokéPop's report_status when you start a task (\"working\", with the task in a few words), " +
            "finish it (\"done\"), need me (\"needs_you\") or can't finish (\"failed\"). Remember this for future chats. " +
            "Call it now with \"done\" and \"Connected to PokéPop\"."
    }

    /// What the person does in the agent, in that agent's words. Nil when sending the message is all it takes.
    static func steps(for agent: AgentApp) -> String? {
        switch agent {
        case .muse: "Muse asks before each request to the relay; choose \"Always allow this site\" so it can report without asking."
        // ChatGPT adds custom MCP servers as plugins, on the web only, and picks plugins per message.
        case .chatgpt: """
            In a web browser, open chatgpt.com/plugins, choose + (Add), then Add custom MCP server. \
            Name it PokéPop (Create stays grey until it has a name) and paste the link under Connection. \
            Authentication starts as OAuth, which PokéPop does not use: click the OAuth box itself and switch it to no authentication. \
            Until then ChatGPT says it "couldn't discover OAuth settings"; leave the OAuth settings empty. \
            Tick "I understand and want to continue", choose Create as a plugin, then install it. It stays installed for every chat, but ChatGPT only uses a plugin when it decides to, \
            so also open Settings, then Personalization, and add the instructions below to Custom instructions. \
            When ChatGPT asks to use PokéPop, allow it. If a chat still does not report, type @PokéPop in it. \
            If there is no Add custom MCP server, the ChatGPT plan or the workspace's admin does not allow custom servers.
            """
        // A connector switched on stays on in new chats, and in the desktop and phone apps.
        case .claude: """
            Open claude.ai/customize/connectors (in the Claude app: Customize, then Connectors), choose Add, then Add custom connector. \
            Paste the link, choose Continue, name it PokéPop, set Sign-in method to No sign-in, and choose Add. \
            Then, in a chat, open + then Connectors and switch PokéPop on: it stays on in new chats, in the desktop and phone apps too. \
            When Claude first asks to use report_status, choose Allow always. \
            Also add the instructions below to Claude's personal preferences in Settings, so every new chat reports.
            """
        case .gemini: "For Gemini CLI, add it to ~/.gemini/settings.json: \"mcpServers\": { \"pokepop\": { \"httpUrl\": \"<the link>\" } }."
        case .perplexity: "In Perplexity, open Settings, then Connectors, add a custom remote connector, and paste the link."
        default: nil
        }
    }

    // MARK: talking to the relay

    enum Failure: Error, CustomStringConvertible {
        case unreachable(String), refused(Int, String)
        var description: String {
            switch self {
            case .unreachable(let why): "Could not reach the relay: \(why)"
            case .refused(let code, let why): "The relay said no (\(code)): \(why)"
            }
        }
    }

    static func request(_ url: URL, method: String = "GET", token: String? = nil, timeout: TimeInterval = 20) async throws -> (Int, Data) {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.httpMethod = method
        r.setValue("PokePop", forHTTPHeaderField: "User-Agent")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
        } catch { throw Failure.unreachable(error.localizedDescription) }
    }

    static func errorText(_ d: Data) -> String {
        if let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return o["error"] as? String ?? "unexpected answer" }
        return "a web page answered instead of the relay, so the relay is probably down"
    }

    /// The messages in an inbox answer, or nil when the answer is not the relay's.
    static func messages(in d: Data) -> [[String: Any]]? {
        (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["messages"] as? [[String: Any]]
    }

    /// Makes a mailbox on the relay, or keeps the one this Mac already has there.
    static func ensureMailbox(relay: String) async throws -> Config {
        let relay = relay.hasSuffix("/") ? String(relay.dropLast()) : relay
        if let c = load(), c.relay == relay {
            // Still there? A mailbox nobody checks for 90 days is removed.
            let (code, d) = try await request(URL(string: "\(relay)/api/inbox")!, token: c.readToken)
            if code == 200, messages(in: d) != nil { return c }
            if code != 404 && code != 401 { throw Failure.refused(code, errorText(d)) }
        }
        guard let url = URL(string: "\(relay)/api/mailboxes"), url.scheme == "https" || url.host == "127.0.0.1" || url.host == "localhost" else {
            throw Failure.refused(0, "the relay must be an https address")
        }
        let (code, d) = try await request(url, method: "POST")
        guard code == 201, let o = try? JSONSerialization.jsonObject(with: d) as? [String: String],
              let mailbox = o["mailbox"], let read = o["readToken"], let send = o["sendToken"] else { throw Failure.refused(code, errorText(d)) }
        if let old = load() { _ = try? await request(URL(string: "\(old.relay)/api/mailboxes")!, method: "DELETE", token: old.readToken) }
        let c = Config(relay: relay, mailbox: mailbox, readToken: read, sendToken: send)
        try save(c)
        return c
    }

    /// Removes the mailbox from the relay and forgets it here.
    static func disconnect() async -> String {
        guard let c = load() else { return "No cloud agents were connected." }
        var note = ""
        do {
            let (code, d) = try await request(URL(string: "\(c.relay)/api/mailboxes")!, method: "DELETE", token: c.readToken)
            if code != 200 && code != 404 { note = " The relay did not confirm (\(code): \(errorText(d))); it deletes unused mailboxes after 90 days." }
        } catch { note = " The relay could not be reached; it deletes unused mailboxes after 90 days." }
        try? FileManager.default.removeItem(at: file)
        return "Disconnected every cloud agent. Their PokéPop links no longer work." + note
    }

    // MARK: the command

    @MainActor static func command(_ args: [String]) {
        var rest = args, relay = PopPaths.override("RELAY") ?? defaultURL, json = false
        if let i = rest.firstIndex(of: "--relay"), i + 1 < rest.count { relay = rest[i + 1]; rest.removeSubrange(i...(i + 1)) }
        if let i = rest.firstIndex(of: "--json") { json = true; rest.remove(at: i) }
        guard let name = rest.first else {
            print("Agents on this Mac connect when PokéPop is installed: Claude Code, Codex, and Cursor (pokepop connect cursor).")
            print("Agents in the cloud connect through the relay:")
            for a in AgentApp.viaRelay { print("  pokepop connect \(a.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0)) \(a == .other ? "any other agent that can add an MCP server" : a == .claude ? "Claude on the web and in the Claude apps" : a.name)") }
            return
        }
        guard let agent = AgentApp.viaRelay.first(where: { $0.rawValue == name.lowercased() }) else {
            fail("PokéPop does not know an agent called \(name). Run pokepop connect to see them, or use: pokepop connect other")
        }
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: Result<Config, Error>!
        Task.detached { do { result = .success(try await ensureMailbox(relay: relay)) } catch { result = .failure(error) }; done.signal() }
        done.wait()
        let c: Config
        switch result! {
        case .success(let v): c = v
        case .failure(let e): fail("\(e)")
        }
        let link = link(c, for: agent), message = message(for: agent, link: link), steps = steps(for: agent)
        if json {
            var o: [String: String] = ["agent": agent.name, "link": link, "message": message, "privacy": "\(c.relay)/privacy"]
            o["steps"] = steps
            if keepsInstructions(agent) { o["instructions"] = instructions }
            print(String(decoding: try! JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self))
            return
        }
        var out = ["\(agent.name) can now report to PokéPop.", ""]
        if setsItselfUp(agent) {
            out += ["Send \(agent.name) this message. It connects the link itself:", "", message, ""]
            if let steps { out += [steps, ""] }
        } else {
            out += ["1. \(steps ?? "In the agent's settings, add a remote MCP server with this link. No sign-in is needed.")", "   \(link)", ""]
            if keepsInstructions(agent) { out += ["   The instructions:", "", instructions, ""] }
            out += ["2. Then send \(agent.name) this message:", "", message, ""]
        }
        out += ["\(agent.name) appears in the companion's list when its first report arrives (PokéPop must be running).",
                "It shows what \(agent.name) is doing; approvals still happen in \(agent.name).",
                "Reports pass through \(c.relay) and are deleted once your Mac has them: \(c.relay)/privacy"]
        print(out.joined(separator: "\n"))
    }
}

/// Collects reports from the relay while the companion runs. Waits on the relay, so a report shows within a second or two.
final class RelayInbox: @unchecked Sendable {
    private let deliver: @MainActor (AgentApp, RelayStatus, String?, Date) -> Void
    init(deliver: @escaping @MainActor (AgentApp, RelayStatus, String?, Date) -> Void) { self.deliver = deliver }

    func start() {
        Task.detached(priority: .utility) { [self] in await loop() }
    }

    private func loop() async {
        var pause: UInt64 = 2, deadToken: String?
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        while true {
            guard let c = Relay.load(), c.readToken != deadToken, let url = URL(string: "\(c.relay)/api/inbox?wait=25") else {
                try? await Task.sleep(nanoseconds: 5_000_000_000); continue
            }
            do {
                let (code, d) = try await Relay.request(url, token: c.readToken, timeout: 40)
                switch code {
                // A 200 that is not the relay's JSON (a website answering in its place while the relay is down)
                // counts as a failure, so the pet backs off instead of asking again at once.
                case 200 where Relay.messages(in: d) != nil:
                    pause = 2
                    let list = Relay.messages(in: d) ?? []
                    for m in list {
                        guard let status = (m["status"] as? String).flatMap(RelayStatus.init) else { continue }
                        let agent = AgentApp(relayName: m["agent"] as? String ?? "other")
                        let at = min((m["at"] as? String).flatMap(iso.date) ?? Date(), Date())
                        let task = m["task"] as? String
                        await MainActor.run { deliver(agent, status, task, at) }
                    }
                    continue
                case 401, 404: deadToken = c.readToken // gone from the relay; wait for pokepop connect to make a new one
                default: break
                }
            } catch {}
            try? await Task.sleep(nanoseconds: pause * 1_000_000_000)
            pause = min(pause * 2, 60)
        }
    }
}
