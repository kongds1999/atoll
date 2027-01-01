import AppKit
import SwiftUI

enum AtollTheme {
    static func color(for status: TaskStatus) -> Color {
        switch status {
        case .queued: Color(nsColor: .systemGray)
        case .inProgress: Color(nsColor: .systemBlue)
        case .forReview: Color(nsColor: .systemOrange)
        case .done: Color(nsColor: .systemGreen)
        case .canceled: Color(nsColor: .systemGray).opacity(0.7)
        }
    }

    static let cardRadius: CGFloat = 14
    static let islandRadius: CGFloat = 18
}

struct StatusDot: View {
    var status: TaskStatus
    var body: some View {
        Circle()
            .fill(AtollTheme.color(for: status))
            .frame(width: 7, height: 7)
    }
}

struct NumberBadge: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}

struct OverlaySurface: View {
    var cornerRadius: CGFloat = AtollTheme.islandRadius

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.black)
    }
}

struct DetailSurface: View {
    var cornerRadius: CGFloat = AtollTheme.islandRadius

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.regularMaterial)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
    }
}

private struct OverlayScrollerFix: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { Self.apply(from: view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { Self.apply(from: nsView) }
    }

    private static func apply(from view: NSView) {
        var node: NSView? = view
        while let current = node {
            if let scroll = current as? NSScrollView {
                scroll.scrollerStyle = .overlay
                scroll.autohidesScrollers = true
                scroll.verticalScroller?.controlSize = .small
                scroll.horizontalScroller?.controlSize = .small
                return
            }
            node = current.superview
        }
        view.window?.contentView.flatMap(applyRecursively)
    }

    private static func applyRecursively(_ view: NSView) {
        if let scroll = view as? NSScrollView {
            scroll.scrollerStyle = .overlay
            scroll.autohidesScrollers = true
            scroll.verticalScroller?.controlSize = .small
            scroll.horizontalScroller?.controlSize = .small
        }
        view.subviews.forEach(applyRecursively)
    }
}

extension View {
    func atollOverlayScrollers() -> some View {
        background(OverlayScrollerFix())
    }
}
