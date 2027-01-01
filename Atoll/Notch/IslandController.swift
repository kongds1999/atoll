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
    private var scrollMonitor: Any?
    private var localScrollMonitor: Any?
    private var dwellWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var alertWork: DispatchWorkItem?
    private var scrollAccumulator: CGFloat = 0
    private var lastScrollSwitch: CFTimeInterval = 0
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
        cancelDwell()
        cancelCollapse()
        // A later overlapping alert must keep whether the board was already
        // open. The island is already in the alerting size by then.
        if presentation.mode != .alerting {
            restoreExpandedAfterAlert = presentation.mode == .expanded
        }
        setMode(.alerting)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.presentation.mode == .alerting else { return }
            // Land where the pointer says: back to the full board if it was
            // open and the pointer is still over it, to the peek glance if
            // the pointer is simply resting on the island, else shut.
            let restored = IslandAlertRestore.restoreMode(
                wasExpanded: self.restoreExpandedAfterAlert,
                pointerOverLiveIsland: self.pointerIsOverIsland(),
                pointerOverRestoreRect: self.expandedHoverRect().contains(NSEvent.mouseLocation)
            )
            self.restoreExpandedAfterAlert = false
            self.setMode(restored)
        }
        alertWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: work)
    }

    private func makeView() -> IslandView {
        IslandView(
            store: store,
            presentation: presentation,
            onOpenBoard: onOpenBoard,
            onSelect: onSelect,
            onExpand: { [weak self] in
                guard let self, self.presentation.mode == .peek else { return }
                self.cancelCollapse()
                self.setMode(.expanded)
            },
            onCollapseToPeek: { [weak self] in
                guard let self, self.presentation.mode == .expanded else { return }
                self.setMode(.peek)
            }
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
        scrollAccumulator = 0
        syncFrame(animated: true)
    }

    private func syncFrame(animated: Bool) {
        let frame = currentTargetFrame()
        let previousTarget = targetFrame
        targetFrame = frame
        let content = presentation.metrics.contentSize(fromPanel: frame.size)
        presentation.targetSize = content
        if presentation.mode != .collapsed {
            presentation.retainedSize = content
        }
        if animated {
            // Store churn that does not move the island must not restart
            // the spring mid-flight.
            let moved = abs(frame.origin.x - previousTarget.origin.x) >= 1
                || abs(frame.origin.y - previousTarget.origin.y) >= 1
                || abs(frame.size.width - previousTarget.size.width) >= 1
                || abs(frame.size.height - previousTarget.size.height) >= 1
            guard moved else { return }
            let expanding = frame.size.width * frame.size.height
                > previousTarget.size.width * previousTarget.size.height
            animator?.animate(to: frame, expanding: expanding)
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
        let priorityCount = store.count(in: .forReview)
            + store.count(in: .inProgress)
            + store.count(in: .queued)
        return presentation.metrics.panelFrame(
            expanded: presentation.mode == .expanded,
            alerting: presentation.mode == .alerting,
            peek: presentation.mode == .peek,
            peekRows: min(priorityCount, 3),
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
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            // Capture the values, not the event, across the actor hop.
            let deltaY = event.scrollingDeltaY
            let inverted = event.isDirectionInvertedFromDevice
            let precise = event.hasPreciseScrollingDeltas
            let momentum = event.momentumPhase != []
            let ended = event.phase == .ended || event.phase == .cancelled
            Task { @MainActor in
                self?.handleScroll(
                    deltaY: deltaY,
                    directionInverted: inverted,
                    precise: precise,
                    momentum: momentum,
                    ended: ended
                )
            }
        }
        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            let deltaY = event.scrollingDeltaY
            let inverted = event.isDirectionInvertedFromDevice
            let precise = event.hasPreciseScrollingDeltas
            let momentum = event.momentumPhase != []
            let ended = event.phase == .ended || event.phase == .cancelled
            Task { @MainActor in
                self?.handleScroll(
                    deltaY: deltaY,
                    directionInverted: inverted,
                    precise: precise,
                    momentum: momentum,
                    ended: ended
                )
            }
            return event
        }
    }

    /// Pull-down to open, push-up to step back, Alcove-style.
    ///
    /// Sign convention: with natural scrolling on
    /// (`isDirectionInvertedFromDevice`), fingers moving down report a
    /// positive `scrollingDeltaY`; with it off, a downward wheel/finger
    /// motion reports negative. Normalising by the inversion flag gives a
    /// gesture delta where positive always means "fingers/wheel moved
    /// down" — the pull that expands — regardless of the system setting.
    private func handleScroll(
        deltaY: CGFloat,
        directionInverted: Bool,
        precise: Bool,
        momentum: Bool,
        ended: Bool
    ) {
        if ended {
            scrollAccumulator = 0
            return
        }
        guard presentation.mode == .peek || presentation.mode == .expanded else { return }
        guard pointerIsOverIsland() else {
            scrollAccumulator = 0
            return
        }
        // In the expanded board, column scrolling belongs to the columns.
        // Only a swipe on the notch strip at the top steps back to peek,
        // the way Alcove's gesture lives on the notch itself. Peek has no
        // scrollable content, so the whole glance accepts the pull.
        if presentation.mode == .expanded, let panel {
            let island = presentation.metrics.islandRect(inPanel: panel.frame)
            guard NSEvent.mouseLocation.y >= island.maxY - 72 else {
                scrollAccumulator = 0
                return
            }
        }
        // Inertia after a flick must not immediately undo the switch.
        guard !momentum else { return }
        let now = CACurrentMediaTime()
        guard now - lastScrollSwitch > 0.6 else {
            scrollAccumulator = 0
            return
        }
        var gestureDelta = directionInverted ? deltaY : -deltaY
        if !precise {
            // A mouse wheel notch reports about one line; scale it into the
            // same range as trackpad point deltas.
            gestureDelta *= 12
        }
        if scrollAccumulator != 0, (scrollAccumulator > 0) != (gestureDelta > 0) {
            scrollAccumulator = gestureDelta
        } else {
            scrollAccumulator += gestureDelta
        }
        switch presentation.mode {
        case .peek where scrollAccumulator >= 24:
            lastScrollSwitch = now
            cancelCollapse()
            setMode(.expanded)
        case .expanded where scrollAccumulator <= -36:
            lastScrollSwitch = now
            setMode(.peek)
        default:
            break
        }
    }

    private func pointerIsOverIsland() -> Bool {
        guard let panel else { return false }
        let live = presentation.metrics.islandRect(inPanel: panel.frame)
        let target = presentation.metrics.islandRect(inPanel: targetFrame)
        // Hysteresis: once open, the island keeps the pointer a little past
        // its edge so resting near the rim does not flicker it shut. The
        // collapsed trigger stays tight so it does not eat menu-bar travel.
        let inset: (dx: CGFloat, dy: CGFloat) = presentation.mode == .collapsed
            ? (dx: -8, dy: -4)
            : (dx: -16, dy: -12)
        return live.union(target)
            .insetBy(dx: inset.dx, dy: inset.dy)
            .contains(NSEvent.mouseLocation)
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

    private func cancelDwell() {
        dwellWork?.cancel()
        dwellWork = nil
    }

    private func cancelCollapse() {
        collapseWork?.cancel()
        collapseWork = nil
    }

    /// Hover must dwell briefly before the peek opens, so brushing past the
    /// notch on the way to a menu does not pop the island.
    private func scheduleDwell() {
        guard dwellWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.dwellWork = nil
            guard self.presentation.mode == .collapsed, self.pointerIsOverIsland() else { return }
            self.setMode(.peek)
        }
        dwellWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func scheduleCollapse() {
        guard collapseWork == nil else { return }
        // The full board gets a longer grace period than the peek: leaving
        // it is more likely to be a reach for something nearby.
        let delay: TimeInterval = presentation.mode == .expanded ? 0.45 : 0.35
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.collapseWork = nil
            guard self.presentation.mode == .peek || self.presentation.mode == .expanded else { return }
            guard !self.pointerIsOverIsland() else { return }
            self.setMode(.collapsed)
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func handlePointer() {
        guard panel != nil else { return }
        if pointerIsOverIsland() {
            cancelCollapse()
            // Keep the create/complete banner up even if the pointer is
            // already over the island. Where it lands afterwards is decided
            // by the alert's own timer, from the pointer position then.
            if presentation.mode == .alerting {
                updateMousePassthrough()
                return
            }
            if presentation.mode == .collapsed {
                scheduleDwell()
            }
        } else {
            cancelDwell()
            if presentation.mode == .peek || presentation.mode == .expanded {
                scheduleCollapse()
            }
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
    /// After an alert: a board that was open reopens only while the pointer
    /// is over where it stood; otherwise a pointer resting on the island
    /// gets the peek glance, and no pointer means fully shut.
    static func restoreMode(
        wasExpanded: Bool,
        pointerOverLiveIsland: Bool,
        pointerOverRestoreRect: Bool
    ) -> IslandMode {
        if wasExpanded, pointerOverRestoreRect || pointerOverLiveIsland {
            return .expanded
        }
        return pointerOverLiveIsland ? .peek : .collapsed
    }

    /// Whether the island stays open at all after the alert (peek counts).
    static func shouldExpand(
        wasExpanded: Bool,
        pointerOverLiveIsland: Bool,
        pointerOverRestoreRect: Bool
    ) -> Bool {
        restoreMode(
            wasExpanded: wasExpanded,
            pointerOverLiveIsland: pointerOverLiveIsland,
            pointerOverRestoreRect: pointerOverRestoreRect
        ) != .collapsed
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
    private var response: CGFloat = 0.38
    private var damping: CGFloat = 0.86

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

    func animate(to frame: CGRect, expanding: Bool) {
        // Opening is a touch springier; closing is quicker and settles
        // without overshooting past the notch.
        response = expanding ? 0.38 : 0.32
        damping = expanding ? 0.86 : 0.92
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
