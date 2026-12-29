import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class IslandController {
    private let store: BoardStore
    private let presentation: IslandPresentation
    private var panel: NSPanel?
    private var hosting: IslandHostingView?
    private var outerBlur: IslandOuterBlurView?
    private var mouseMonitor: Any?
    private var localMonitor: Any?
    private var collapseWork: DispatchWorkItem?
    private var alertWork: DispatchWorkItem?
    private var animator: IslandFrameAnimator?
    private var targetFrame: CGRect = .zero
    private var restoreExpandedAfterAlert = false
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

        let container = IslandContainerView(frame: CGRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.layer?.masksToBounds = false

        let blur = IslandOuterBlurView(frame: container.bounds)
        blur.configure()
        blur.autoresizingMask = [.width, .height]
        container.addSubview(blur)

        let hosting = IslandHostingView(rootView: makeView())
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.masksToBounds = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.layer?.isOpaque = false
        container.addSubview(hosting)
        panel.contentView = container
        panel.orderFrontRegardless()

        self.panel = panel
        self.hosting = hosting
        self.outerBlur = blur
        self.animator = IslandFrameAnimator(panel: panel) { [weak self] frame in
            self?.applyPanelFrame(frame)
        }
        applyPanelFrame(frame)
        let content = presentation.metrics.contentSize(fromPanel: frame.size)
        presentation.targetSize = content
        presentation.retainedSize = content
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
        // A later overlapping alert must keep whether the board was already
        // open. The island is already in the alerting size by then.
        if presentation.mode != .alerting {
            restoreExpandedAfterAlert = presentation.mode == .expanded
        }
        setMode(.alerting)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.presentation.mode == .alerting else { return }
            // Reopen an already expanded board only while the pointer is over
            // the board as it stands now. A collapsed island stays shut unless
            // the pointer is actually on the island.
            let reopen = IslandAlertRestore.shouldExpand(
                wasExpanded: self.restoreExpandedAfterAlert,
                pointerOverLiveIsland: self.pointerIsOverIsland(),
                pointerOverRestoreRect: self.expandedHoverRect().contains(NSEvent.mouseLocation)
            )
            self.restoreExpandedAfterAlert = false
            self.setMode(reopen ? .expanded : .collapsed)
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
        let content = presentation.metrics.contentSize(fromPanel: frame.size)
        presentation.targetSize = content
        if presentation.mode != .collapsed {
            presentation.retainedSize = content
        }
        if animated {
            animator?.animate(to: frame)
        } else {
            animator?.jump(to: frame)
        }
    }

    private func applyPanelFrame(_ frame: CGRect) {
        presentation.panelSize = presentation.metrics.contentSize(fromPanel: frame.size)
        hosting?.interactiveRect = interactiveRect(for: frame.size)
        outerBlur?.apply(mode: presentation.layoutMode, metrics: presentation.metrics, panelSize: frame.size)
        updateMousePassthrough()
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

    private func interactiveRect(for size: CGSize) -> CGRect {
        let pad = NotchMetrics.blurPad
        return CGRect(
            x: pad,
            y: 0,
            width: max(size.width - pad * 2, 0),
            height: max(size.height - pad, 0)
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
        guard let panel else { return false }
        let live = presentation.metrics.islandRect(inPanel: panel.frame)
        let target = presentation.metrics.islandRect(inPanel: targetFrame)
        return live.union(target).insetBy(dx: -8, dy: -6).contains(NSEvent.mouseLocation)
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
        return presentation.metrics.islandRect(inPanel: frame).insetBy(dx: -8, dy: -6)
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
                updateMousePassthrough()
                return
            }
            alertWork?.cancel()
            if presentation.mode != .expanded {
                setMode(.expanded)
            }
        } else if presentation.mode == .expanded {
            scheduleCollapse()
        }
        updateMousePassthrough()
    }

    /// The blur margin is part of the panel, and hit testing alone still leaves
    /// that window in front of the apps underneath. Ignore mouse events unless
    /// the pointer is on the island itself.
    private func updateMousePassthrough() {
        guard let panel else { return }
        let islandFrame = presentation.metrics.islandRect(inPanel: panel.frame)
        panel.ignoresMouseEvents = !islandFrame.contains(NSEvent.mouseLocation)
    }
}

final class IslandContainerView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        // Transparent blur margins must not eat clicks meant for windows underneath.
        return hit === self ? nil : hit
    }
}

enum IslandAlertRestore {
    /// Collapsed islands expand only from a real hover. An island that was
    /// already open may reopen from the board bounds after the alert.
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

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // hitTest receives the point in the unflipped container. Convert into this
        // flipped hosting view so the island, pinned to the top, stays clickable.
        let local = convert(point, from: superview)
        guard interactiveRect.contains(local) else { return nil }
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

        current.size.width = spring(current.size.width, target.size.width, velocity: &sizeVelocity.dx, dt: dt)
        current.size.height = spring(current.size.height, target.size.height, velocity: &sizeVelocity.dy, dt: dt)
        // Keep the top edge pinned to the notch while the panel grows and shrinks.
        current.origin.x = target.midX - current.size.width / 2
        current.origin.y = target.maxY - current.size.height

        if settled {
            current = target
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
            && abs(sizeVelocity.dx) < 8
            && abs(sizeVelocity.dy) < 8
    }

    private func spring(_ value: CGFloat, _ target: CGFloat, velocity: inout CGFloat, dt: CGFloat) -> CGFloat {
        let response: CGFloat = 0.42
        let damping: CGFloat = 0.88
        let omega = 2 * .pi / response
        let stiffness = omega * omega
        let dampingCoeff = 2 * damping * omega
        let acceleration = -stiffness * (value - target) - dampingCoeff * velocity
        velocity += acceleration * dt
        return value + velocity * dt
    }

    private func apply(_ frame: CGRect) {
        panel?.setFrame(frame, display: true)
        if let content = panel?.contentView {
            content.frame = CGRect(origin: .zero, size: frame.size)
            content.subviews.forEach { $0.frame = content.bounds }
        }
        onFrame(frame)
    }
}
