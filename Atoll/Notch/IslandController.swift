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
    private var expandedHoverRectAtRest: CGRect = .zero
    private var restoreExpandedAfterAlert = false
    private var restoreHoverRect: CGRect = .zero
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
                guard let self else { return }
                // Remember the board the pointer was hovering before a status
                // change resizes it, so the post-alert restore can still see
                // a pointer that stayed on the old lower or outer edge.
                if self.presentation.mode == .expanded {
                    self.rememberExpandedHoverRect()
                }
                self.syncFrame(animated: true)
                if self.presentation.mode == .expanded {
                    self.rememberExpandedHoverRect()
                }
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
        // A later overlapping alert must keep the hover snapshot from the
        // first one. The island is already in the alerting size by then.
        if presentation.mode != .alerting {
            if presentation.mode == .expanded {
                rememberExpandedHoverRect()
                restoreExpandedAfterAlert = true
                restoreHoverRect = expandedHoverRectAtRest
            } else {
                restoreExpandedAfterAlert = false
                restoreHoverRect = .zero
            }
        }
        setMode(.alerting)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.presentation.mode == .alerting else { return }
            // Reopen an already expanded board only while the pointer is still
            // over the board that was showing. A collapsed island stays shut
            // unless the pointer is actually on the island.
            let reopen = IslandAlertRestore.shouldExpand(
                wasExpanded: self.restoreExpandedAfterAlert,
                pointerOverLiveIsland: self.pointerIsOverIsland(),
                pointerOverRestoreRect: self.restoreHoverRect.contains(NSEvent.mouseLocation)
            )
            self.restoreExpandedAfterAlert = false
            self.restoreHoverRect = .zero
            self.setMode(reopen ? .expanded : .collapsed)
            if reopen && !self.pointerIsOverIsland() {
                self.scheduleCollapse()
            }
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
        if mode == .expanded {
            rememberExpandedHoverRect()
        } else if mode == .collapsed {
            expandedHoverRectAtRest = .zero
        }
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

    private func rememberExpandedHoverRect() {
        let current = expandedHoverRect()
        if expandedHoverRectAtRest.width < 1 || expandedHoverRectAtRest.height < 1 {
            expandedHoverRectAtRest = current
        } else {
            expandedHoverRectAtRest = expandedHoverRectAtRest.union(current)
        }
    }

    private func scheduleCollapse() {
        collapseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.setMode(.collapsed)
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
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
            scheduleCollapse()
        }
    }
}

enum IslandAlertRestore {
    /// Collapsed islands expand only from a real hover. An island that was
    /// already open may reopen from the board bounds captured before the alert.
    static func shouldExpand(
        wasExpanded: Bool,
        pointerOverLiveIsland: Bool,
        pointerOverRestoreRect: Bool
    ) -> Bool {
        if wasExpanded {
            return pointerOverRestoreRect || pointerOverLiveIsland
        }
        return pointerOverLiveIsland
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
