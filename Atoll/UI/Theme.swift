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
        if #available(macOS 26.0, *) {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.black.opacity(0.82))
                .glassEffect(.regular.tint(.black.opacity(0.35)), in: .rect(cornerRadius: cornerRadius))
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.black.opacity(0.88))
        }
    }
}

struct OverlayCapsuleButton: View {
    var title: String
    var prominent: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(prominent ? 0.2 : 0.12), in: Capsule())
        }
        .buttonStyle(.plain)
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

private struct OverlayEscapeMonitor: NSViewRepresentable {
    var isActive: Bool
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isActive: isActive, onEscape: onEscape)
    }

    func makeNSView(context: Context) -> NSView {
        context.coordinator.install()
        return NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isActive = isActive
        context.coordinator.onEscape = onEscape
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    final class Coordinator {
        var isActive: Bool
        var onEscape: () -> Void
        private var monitor: Any?

        init(isActive: Bool, onEscape: @escaping () -> Void) {
            self.isActive = isActive
            self.onEscape = onEscape
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isActive, event.keyCode == 53 else { return event }
                if let keyWindow = NSApp.keyWindow, keyWindow.attachedSheet != nil || keyWindow.sheetParent != nil {
                    return event
                }
                self.onEscape()
                return nil
            }
        }

        func uninstall() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }
    }
}

extension View {
    func atollOverlayScrollers() -> some View {
        background(OverlayScrollerFix())
    }

    func atollOverlayEscape(isActive: Bool, onEscape: @escaping () -> Void) -> some View {
        background(OverlayEscapeMonitor(isActive: isActive, onEscape: onEscape))
    }
}
