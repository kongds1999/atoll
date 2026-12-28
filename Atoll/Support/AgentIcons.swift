import AppKit
import SwiftUI

@MainActor
enum AgentIcons {
    private static var cache: [String: NSImage] = [:]

    static func image(for source: SessionSource) -> NSImage {
        if let cached = cache[source.rawValue] {
            return cached
        }
        let image = bundledIcon(for: source) ?? installedIcon(for: source) ?? fallbackIcon()
        cache[source.rawValue] = image
        return image
    }

    private static func installedIcon(for source: SessionSource) -> NSImage? {
        for bundleID in bundleIDs(for: source) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { continue }
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 64, height: 64)
            return icon
        }
        return nil
    }

    private static func bundledIcon(for source: SessionSource) -> NSImage? {
        guard let name = assetName(for: source), let image = NSImage(named: name) else { return nil }
        image.size = NSSize(width: 64, height: 64)
        return image
    }

    private static func fallbackIcon() -> NSImage {
        if let bundled = NSImage(named: "FallbackIcon") {
            bundled.size = NSSize(width: 64, height: 64)
            return bundled
        }
        let image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: "自定义") ?? NSImage()
        image.size = NSSize(width: 64, height: 64)
        return image
    }

    private static func assetName(for source: SessionSource) -> String? {
        switch source {
        case .grokBuild: "GrokIcon"
        case .cursor: "CursorIcon"
        case .claude: "ClaudeIcon"
        case .codex: "CodexIcon"
        case .gemini: "GeminiIcon"
        case .copilot: "CopilotIcon"
        case .windsurf: "WindsurfIcon"
        case .custom: "FallbackIcon"
        }
    }

    private static func bundleIDs(for source: SessionSource) -> [String] {
        switch source {
        case .grokBuild:
            ["com.todesktop.230313mzl4w4u92", "co.anysphere.cursor", "com.cursor.Cursor"]
        case .cursor:
            ["com.todesktop.230313mzl4w4u92", "com.cursor.Cursor", "co.anysphere.cursor"]
        case .claude:
            ["com.anthropic.claudefordesktop", "com.anthropic.claude"]
        case .codex:
            ["com.openai.codex", "com.openai.chat", "com.openai.chatgpt"]
        case .gemini:
            ["com.google.GeminiMacOS", "com.google.gemini"]
        case .copilot:
            ["com.github.githubapp", "com.github.GitHubClient", "com.github.stormbreaker.prod"]
        case .windsurf:
            ["com.exafunction.windsurf", "com.windsurf.app"]
        case .custom:
            []
        }
    }
}

struct AgentIconView: View {
    var source: SessionSource
    var size: CGFloat = 14

    var body: some View {
        Image(nsImage: AgentIcons.image(for: source))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }
            .accessibilityLabel(source.title)
    }
}
