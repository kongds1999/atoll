import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class IslandController {
    private let store: BoardStore
    private let presentation: IslandPresentation
    private var panel: NSPanel?
    private var hosting: IslandHostingView?
    private var mouseMonitor: Any?
    private var localMonitor: Any?
    private var collapseWork: DispatchWorkItem?
    private var alertWork: DispatchWorkItem?
    private var animator: IslandFrameAnimator?
    private var targetFrame: CGRect = .zero
    private let onOpenBoard: () -> Void
    private let onSelect: (BoardTask) -> Void

    init(store: BoardStore, onOpenBoard: @escaping () -> Void, onSelect: @escaping (BoardTask) -> Void) {
        self.store = store
        self.onOpenBoard = onOpenBoard
        self.onSelect = onSelect
        self.presentation = IslandPresentation(metrics: NotchMetrics.current())
    }

    func start() {
        presentation.metrics = NotchMetrics.current()
        let frame = currentTargetFrame()
        targetFrame = frame

        let panel = NSPanel(
            contentRect: frame,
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
        hosting.sizingOptions = []
        hosting.frame = panel.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.orderFrontRegardless()

        self.panel = panel
        self.hosting = hosting
        self.animator = IslandFrameAnimator(panel: panel) { [weak self] frame in
            self?.presentation.panelSize = frame.size
            self?.hosting?.interactiveRect = CGRect(origin: .zero, size: frame.size)
        }
        presentation.panelSize = frame.size
        presentation.targetSize = frame.size
        presentation.retainedSize = frame.size
        animator?.jump(to: frame)
        installMonitors()
        _ = store.addListener { [weak self] _ in
            Task { @MainActor in
                self?.syncFrame(animated: true)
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
        collapseWork?.cancel()
        setMode(.alerting)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.presentation.mode == .alerting else { return }
            // The alert shrinks the island, so a stationary pointer can sit on
            // the lower board. Reopen only while the pointer is still inside
            // the expanded island, including after a later overlapping alert.
            self.setMode(self.pointerIsOverExpandedIsland() ? .expanded : .collapsed)
        }
        alertWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: work)
    }

    private func makeView() -> IslandView {
        IslandView(
            store: store,
            presentation: presentation,
            onOpenBoard: onOpenBoard,
            onSelect: onSelect
        )
    }

    private func reposition() {
        presentation.metrics = NotchMetrics.current()
        syncFrame(animated: false)
    }

    private func setMode(_ mode: IslandMode) {
        guard presentation.mode != mode else { return }
        if mode != .collapsed {
            presentation.retainedMode = mode
        }
        presentation.mode = mode
        syncFrame(animated: true)
    }

    private func syncFrame(animated: Bool) {
        let frame = currentTargetFrame()
        targetFrame = frame
        presentation.targetSize = frame.size
        if presentation.mode != .collapsed {
            presentation.retainedSize = frame.size
        }
        if animated {
            animator?.animate(to: frame)
        } else {
            presentation.panelSize = frame.size
            animator?.jump(to: frame)
        }
        hosting?.interactiveRect = CGRect(origin: .zero, size: panel?.frame.size ?? frame.size)
    }

    private func currentTargetFrame() -> CGRect {
        let openColumns = TaskStatus.boardOrder.filter { store.count(in: $0) > 0 }
        let emptyColumns = TaskStatus.boardOrder.count - openColumns.count
        let tallestColumn = openColumns.map { store.count(in: $0) }.max() ?? 0
        return presentation.metrics.panelFrame(
            expanded: presentation.mode == .expanded,
            alerting: presentation.mode == .alerting,
            tallestColumn: tallestColumn,
            openColumns: openColumns.count,
            emptyColumns: emptyColumns
        )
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

    private func pointerIsOverIsland() -> Bool {
        guard panel != nil else { return false }
        let location = NSEvent.mouseLocation
        let live = panel?.frame ?? targetFrame
        let hoverRect = live.union(targetFrame).insetBy(dx: -10, dy: -8)
        return hoverRect.contains(location)
    }

    private func pointerIsOverExpandedIsland() -> Bool {
        guard panel != nil else { return false }
        return expandedHoverRect().contains(NSEvent.mouseLocation)
    }

    private func expandedHoverRect() -> CGRect {
        let openColumns = TaskStatus.boardOrder.filter { store.count(in: $0) > 0 }
        let emptyColumns = TaskStatus.boardOrder.count - openColumns.count
        let tallestColumn = openColumns.map { store.count(in: $0) }.max() ?? 0
        let frame = presentation.metrics.panelFrame(
            expanded: true,
            alerting: false,
            tallestColumn: tallestColumn,
            openColumns: openColumns.count,
            emptyColumns: emptyColumns
        )
        return frame.insetBy(dx: -10, dy: -8)
    }

    private func handlePointer() {
        guard panel != nil else { return }
        if pointerIsOverIsland() {
            collapseWork?.cancel()
            // Keep the create/complete banner up even if the pointer is already
            // over the island. Hover can still open the board after the alert.
            if presentation.mode == .alerting {
                return
            }
            alertWork?.cancel()
            if presentation.mode != .expanded {
                setMode(.expanded)
            }
        } else if presentation.mode == .expanded {
            collapseWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.setMode(.collapsed)
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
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

@MainActor
private final class IslandFrameAnimator: NSObject {
    private weak var panel: NSPanel?
    private let onFrame: (CGRect) -> Void
    private var displayLink: CADisplayLink?
    private var current = CGRect.zero
    private var target = CGRect.zero
    private var velocity = CGVector(dx: 0, dy: 0)
    private var sizeVelocity = CGVector(dx: 0, dy: 0)
    private var lastTick = CACurrentMediaTime()

    init(panel: NSPanel, onFrame: @escaping (CGRect) -> Void) {
        self.panel = panel
        self.onFrame = onFrame
        self.current = panel.frame
        self.target = panel.frame
        super.init()
    }

    func jump(to frame: CGRect) {
        stop()
        current = frame
        target = frame
        velocity = .zero
        sizeVelocity = .zero
        apply(frame)
    }

    func animate(to frame: CGRect) {
        target = frame
        if current == .zero {
            current = panel?.frame ?? frame
        }
        start()
    }

    private func start() {
        guard displayLink == nil, let panel else { return }
        lastTick = CACurrentMediaTime()
        let link = panel.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        tick()
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTick, 1.0 / 120.0), 1.0 / 30.0)
        lastTick = now

        current.origin.x = spring(current.origin.x, target.origin.x, velocity: &velocity.dx, dt: dt)
        current.origin.y = spring(current.origin.y, target.origin.y, velocity: &velocity.dy, dt: dt)
        current.size.width = spring(current.size.width, target.size.width, velocity: &sizeVelocity.dx, dt: dt)
        current.size.height = spring(current.size.height, target.size.height, velocity: &sizeVelocity.dy, dt: dt)

        if settled {
            current = target
            velocity = .zero
            sizeVelocity = .zero
            apply(current)
            stop()
            return
        }
        apply(current)
    }

    private var settled: Bool {
        abs(current.origin.x - target.origin.x) < 0.35
            && abs(current.origin.y - target.origin.y) < 0.35
            && abs(current.size.width - target.size.width) < 0.35
            && abs(current.size.height - target.size.height) < 0.35
            && abs(velocity.dx) < 8
            && abs(velocity.dy) < 8
            && abs(sizeVelocity.dx) < 8
            && abs(sizeVelocity.dy) < 8
    }

    private func spring(_ value: CGFloat, _ target: CGFloat, velocity: inout CGFloat, dt: CGFloat) -> CGFloat {
        let response: CGFloat = 0.44
        let damping: CGFloat = 0.90
        let omega = 2 * .pi / response
        let stiffness = omega * omega
        let dampingCoeff = 2 * damping * omega
        let acceleration = -stiffness * (value - target) - dampingCoeff * velocity
        velocity += acceleration * dt
        return value + velocity * dt
    }

    private func apply(_ frame: CGRect) {
        panel?.setFrame(frame, display: true)
        onFrame(frame)
    }
}
