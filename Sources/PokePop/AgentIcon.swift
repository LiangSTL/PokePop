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
        case .gemini, .manus, .other: []
        }
    }

    var installedApp: URL? { bundleIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first }

    /// Where the agent lives when it has no app on this Mac.
    var website: URL? {
        switch self {
        case .chatgpt: URL(string: "https://chatgpt.com")
        case .gemini: URL(string: "https://gemini.google.com")
        case .manus: URL(string: "https://manus.im")
        case .perplexity: URL(string: "https://www.perplexity.ai")
        case .claude: URL(string: "https://claude.ai")
        default: nil
        }
    }
}

/// The agent's own app icon, taken from the installed app, or its initial when the app is not installed.
struct AgentIcon: View {
    let app: AgentApp
    var size: CGFloat = 16

    @MainActor private static var cache: [AgentApp: NSImage] = [:]
    @MainActor private static func icon(_ app: AgentApp) -> NSImage? {
        if let i = cache[app] { return i }
        guard let url = app.installedApp else { return nil }
        let i = NSWorkspace.shared.icon(forFile: url.path)
        cache[app] = i
        return i
    }

    var body: some View {
        Group {
            if let image = Self.icon(app) {
                Image(nsImage: image).resizable().interpolation(.high)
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
