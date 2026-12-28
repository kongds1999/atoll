import AppKit
import SwiftUI

@MainActor
final class IslandController {
    private let store: BoardStore
    private var panel: NSPanel?
    private var hosting: IslandHostingView?
    private var metrics = NotchMetrics.current()
    private var mode: IslandMode = .collapsed
    private var mouseMonitor: Any?
    private var localMonitor: Any?
    private var collapseWork: DispatchWorkItem?
    private var alertWork: DispatchWorkItem?
    private let onOpenBoard: () -> Void
    private let onSelect: (BoardTask) -> Void

    init(store: BoardStore, onOpenBoard: @escaping () -> Void, onSelect: @escaping (BoardTask) -> Void) {
        self.store = store
        self.onOpenBoard = onOpenBoard
        self.onSelect = onSelect
    }

    func start() {
        metrics = NotchMetrics.current()
        let panel = NSPanel(
            contentRect: metrics.panelFrame(expanded: false, alerting: false),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.ignoresMouseEvents = false

        let hosting = IslandHostingView(rootView: makeView())
        hosting.frame = panel.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.orderFrontRegardless()

        self.panel = panel
        self.hosting = hosting
        installMonitors()
        _ = store.addListener { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reposition()
            }
        }
    }

    func presentStatusChange() {
        alertWork?.cancel()
        setMode(.alerting)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode == .alerting else { return }
            self.setMode(.collapsed)
        }
        alertWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: work)
    }

    private func makeView() -> IslandView {
        IslandView(
            store: store,
            mode: mode,
            metrics: metrics,
            onOpenBoard: onOpenBoard,
            onSelect: onSelect
        )
    }

    private func refresh() {
        hosting?.rootView = makeView()
        hosting?.interactiveRect = interactiveRect()
        reposition()
    }

    private func reposition() {
        metrics = NotchMetrics.current()
        let groupCount = TaskStatus.boardOrder.filter { store.count(in: $0) > 0 }.count
        let frame = metrics.panelFrame(
            expanded: mode == .expanded,
            alerting: mode == .alerting,
            taskCount: store.tasks.count,
            groupCount: groupCount
        )
        panel?.setFrame(frame, display: true, animate: false)
        hosting?.interactiveRect = interactiveRect()
    }

    private func setMode(_ mode: IslandMode) {
        guard self.mode != mode else { return }
        self.mode = mode
        refresh()
    }

    private func interactiveRect() -> CGRect {
        guard let panel else { return .zero }
        return CGRect(origin: .zero, size: panel.frame.size)
    }

    private func installMonitors() {
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.handlePointer()
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor in
                self?.handlePointer()
            }
            return event
        }
    }

    private func handlePointer() {
        guard let panel else { return }
        let location = NSEvent.mouseLocation
        let hoverRect = panel.frame.insetBy(dx: -8, dy: -6)
        if hoverRect.contains(location) {
            collapseWork?.cancel()
            if mode != .expanded {
                setMode(.expanded)
            }
        } else if mode == .expanded {
            collapseWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.setMode(.collapsed)
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
        }
    }
}

final class IslandHostingView: NSHostingView<IslandView> {
    var interactiveRect: CGRect = .zero

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard interactiveRect.contains(point) else { return nil }
        return super.hitTest(point)
    }
}
