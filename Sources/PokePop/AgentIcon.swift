import AppKit
import PetCore
import SwiftUI

extension AgentApp {
    /// The Mac apps the agent belongs to, first match wins. Claude Code and Codex may run in a terminal; their app's icon still names them.
    var bundleIDs: [String] {
        switch self {
        case .claude: ["com.anthropic.claudefordesktop"]
        case .codex: ["com.openai.codex"]
        case .cursor: ["com.todesktop.230313mzl4w4u92"]
        case .muse: ["com.meta.endo"]
        case .grokbot: ["com.anysphere.sand"]
        case .chatgpt: ["com.openai.chat", "com.openai.codex"]
        case .perplexity: ["ai.perplexity.mac"]
        default: []
        }
    }

    var installedApp: URL? { bundleIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first }

    /// Where the agent lives on the web: opened when it has no app on this Mac, and where its logo comes from.
    var website: URL? {
        let host: String? = switch self {
        case .claude: "claude.ai"
        case .codex: "chatgpt.com/codex"
        case .cursor: "cursor.com"
        case .muse: "muse.ai"
        case .grokbot: "grok.com"
        case .hermes: "hermes-agent.nousresearch.com"
        case .openclaw: "openclaw.ai"
        case .chatgpt: "chatgpt.com"
        case .gemini: "gemini.google.com"
        case .manus: "manus.im"
        case .poke: "poke.com"
        case .hark: "hark.com"
        case .instinct: "instinct.com"
        case .wabi: "wabi.ai"
        case .perplexity: "www.perplexity.ai"
        case .lindy: "www.lindy.ai"
        case .genspark: "www.genspark.ai"
        case .copilot: "copilot.microsoft.com"
        case .turnstone: "turnstone.bot"
        case .other: nil
        }
        return host.flatMap { URL(string: "https://" + $0) }
    }

    /// The page whose icon is the agent's logo, when it is not the page people open.
    var logoPage: URL? {
        switch self {
        case .claude: URL(string: "https://claude.com")
        case .codex: URL(string: "https://openai.com/codex")
        default: website
        }
    }
}

/// Agents' logos: the installed app's icon, else the icon their website shows, downloaded once and kept in ~/.pokepop/logos.
@MainActor final class Logos: ObservableObject {
    static let shared = Logos()
    @Published private(set) var images: [AgentApp: NSImage] = [:]
    private var asked: Set<AgentApp> = []

    nonisolated static var folder: URL { PopPaths.home.appendingPathComponent("logos", isDirectory: true) }
    nonisolated static func file(_ app: AgentApp) -> URL { folder.appendingPathComponent(app.rawValue + ".png") }

    func image(_ app: AgentApp) -> NSImage? {
        if let i = images[app] { return i }
        guard !asked.contains(app) else { return nil }
        asked.insert(app)
        if let url = app.installedApp {
            let i = NSWorkspace.shared.icon(forFile: url.path)
            images[app] = i
            return i
        }
        let file = Self.file(app)
        let fresh = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow < 30 * 86400 } ?? false
        if let i = NSImage(contentsOf: file) {
            images[app] = i
            if fresh { return i }
        }
        guard let page = app.logoPage else { return images[app] }
        Task.detached(priority: .utility) {
            guard let png = await Self.download(from: page) else { return }
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? png.write(to: Self.file(app), options: .atomic)
            await MainActor.run { if let i = NSImage(data: png) { self.images[app] = i } }
        }
        return images[app]
    }

    /// Reads the page's icon links and takes the largest picture that opens, as a 128-point PNG. SVG is skipped.
    nonisolated static func download(from page: URL) async -> Data? {
        var candidates: [(URL, Int)] = []
        if let html = await get(page).flatMap({ String(data: $0, encoding: .utf8) }) {
            candidates = iconLinks(in: html, base: page)
        }
        for path in ["/apple-touch-icon.png", "/favicon.ico"] {
            if let u = URL(string: path, relativeTo: page)?.absoluteURL { candidates.append((u, path.hasSuffix(".png") ? 180 : 16)) }
        }
        for (url, _) in candidates.sorted(by: { $0.1 > $1.1 }) {
            guard let data = await get(url), let image = NSImage(data: data), image.isValid,
                  let rep = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide }), rep.pixelsWide >= 16 || rep.pixelsWide == 0 else { continue }
            if let png = squarePNG(image) { return png }
        }
        return nil
    }

    nonisolated static func iconLinks(in html: String, base: URL) -> [(URL, Int)] {
        func all(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
            (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        }
        let tags = all("<link\\b[^>]*>", in: html).compactMap { Range($0.range, in: html).map { String(html[$0]) } }
        return tags.compactMap { tag in
            func attribute(_ name: String) -> String? {
                all("\\b\(name)\\s*=\\s*[\"']([^\"']*)[\"']", in: tag).first.flatMap { Range($0.range(at: 1), in: tag) }.map { String(tag[$0]) }
            }
            guard let rel = attribute("rel")?.lowercased(), rel.contains("icon"), !rel.contains("mask"),
                  let href = attribute("href")?.replacingOccurrences(of: "&amp;", with: "&"),
                  !href.lowercased().contains(".svg"), !href.hasPrefix("data:"),
                  let url = URL(string: href, relativeTo: base)?.absoluteURL, url.scheme == "https" else { return nil }
            let sizes = (attribute("sizes") ?? "").split(separator: " ").compactMap { Int($0.lowercased().split(separator: "x").first ?? "") }
            let size = sizes.max() ?? (rel.contains("apple") ? 180 : 32)
            return (url, size)
        }
    }

    nonisolated private static func get(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) PokePop", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 3_000_000 else { return nil }
        return data
    }

    nonisolated private static func squarePNG(_ image: NSImage) -> Data? {
        let side = 128
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}

/// The agent's logo, or its initial while there is none.
struct AgentIcon: View {
    let app: AgentApp
    var size: CGFloat = 16
    @ObservedObject private var logos = Logos.shared

    var body: some View {
        Group {
            if let image = logos.image(app) {
                Image(nsImage: image).resizable().interpolation(.high)
                    .clipShape(RoundedRectangle(cornerRadius: app.installedApp == nil ? size * 0.22 : 0))
            } else {
                RoundedRectangle(cornerRadius: size * 0.24).fill(Color.secondary.opacity(0.18))
                    .overlay(Text(String(app.name.prefix(1))).font(.system(size: size * 0.6, weight: .bold)).foregroundStyle(.secondary))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(app.name)
        .help(app.name)
    }
}

/// Every agent PokePop knows, with its logo: `pokepop logos <file.png>`. Downloads the logos it does not have yet.
struct LogoSheet: View {
    static let apps: [AgentApp] = [.claude, .codex, .cursor] + AgentApp.viaRelay.filter { $0 != .claude }

    @MainActor static func write(to path: String) {
        let missing = apps.filter { $0.installedApp == nil && $0.logoPage != nil && !FileManager.default.fileExists(atPath: Logos.file($0).path) }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await withTaskGroup(of: Void.self) { group in
                for app in missing {
                    group.addTask {
                        guard let page = app.logoPage, let png = await Logos.download(from: page) else { print("No logo for \(app.name)"); return }
                        try? FileManager.default.createDirectory(at: Logos.folder, withIntermediateDirectories: true)
                        try? png.write(to: Logos.file(app), options: .atomic)
                    }
                }
            }
            done.signal()
        }
        while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        PokePop.write(LogoSheet(), to: path)
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(120), spacing: 12), count: 5), alignment: .leading, spacing: 14) {
            ForEach(Self.apps, id: \.self) { app in
                HStack(spacing: 8) {
                    AgentIcon(app: app, size: 24)
                    Text(app.name).font(.system(size: 13, weight: .medium))
                }
            }
        }
        .padding(20).background(Color.white).environment(\.colorScheme, .light)
    }
}
