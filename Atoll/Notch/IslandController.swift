import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class IslandSession {
    var mode: IslandMode = .collapsed
    var retainedMode: IslandMode = .expanded
    var metrics: NotchMetrics
    var panelSize: CGSize

    init(metrics: NotchMetrics) {
        self.metrics = metrics
        self.panelSize = metrics.collapsedSize
    }

    var layoutMode: IslandMode {
        if mode != .collapsed { return mode }
        let content = metrics.contentSize(fromPanel: panelSize)
        if content.height > metrics.collapsedSize.height + 10 || content.width > metrics.collapsedSize.width + 24 {
            return retainedMode == .collapsed ? .expanded : retainedMode
        }
        return .collapsed
    }
}

@MainActor
final class IslandController {
    private let store: BoardStore
    private var panel: NSPanel?
    private var hosting: IslandHostingView?
    private var outerBlur: IslandOuterBlurView?
    private var metrics = NotchMetrics.current()
    private var session: IslandSession
    private var animator: IslandFrameAnimator?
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
        self.session = IslandSession(metrics: NotchMetrics.current())
    }

    func start() {
        metrics = NotchMetrics.current()
        session.metrics = metrics
        let frame = currentTargetFrame()
        session.panelSize = frame.size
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
        animator = IslandFrameAnimator(panel: panel) { [weak self] frame in
            self?.session.panelSize = frame.size
            self?.hosting?.interactiveRect = self?.interactiveRect(for: frame.size) ?? CGRect(origin: .zero, size: frame.size)
            self?.refreshOuterBlur(panelSize: frame.size)
            self?.updateMousePassthrough()
        }
        animator?.jump(to: frame)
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
            guard let self, self.session.mode == .alerting else { return }
            self.setMode(.collapsed)
        }
        alertWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: work)
    }

    private func makeView() -> IslandView {
        IslandView(
            store: store,
            session: session,
            onOpenBoard: onOpenBoard,
            onSelect: onSelect
        )
    }

    private func refresh() {
        hosting?.interactiveRect = interactiveRect()
        refreshOuterBlur()
        syncFrame(animated: true)
    }

    private func reposition() {
        metrics = NotchMetrics.current()
        session.metrics = metrics
        syncFrame(animated: false)
    }

    private func setMode(_ mode: IslandMode) {
        guard session.mode != mode else { return }
        if mode != .collapsed {
            session.retainedMode = mode
        }
        session.mode = mode
        syncFrame(animated: true)
    }

    private func syncFrame(animated: Bool) {
        let frame = currentTargetFrame()
        if animated {
            animator?.animate(to: frame)
        } else {
            session.panelSize = frame.size
            animator?.jump(to: frame)
        }
        hosting?.interactiveRect = interactiveRect()
        refreshOuterBlur()
        updateMousePassthrough()
    }

    private func refreshOuterBlur(panelSize: CGSize? = nil) {
        let size = panelSize ?? panel?.frame.size ?? session.panelSize
        outerBlur?.apply(mode: session.layoutMode, metrics: metrics, panelSize: size)
    }

    private func currentTargetFrame() -> CGRect {
        metrics.panelFrame(
            expanded: session.mode == .expanded,
            alerting: session.mode == .alerting
        )
    }

    private func interactiveRect() -> CGRect {
        guard let panel else { return .zero }
        return interactiveRect(for: panel.frame.size)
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

    private func handlePointer() {
        guard let panel else { return }
        let location = NSEvent.mouseLocation
        let pad = NotchMetrics.blurPad
        let islandFrame = CGRect(
            x: panel.frame.minX + pad,
            y: panel.frame.minY + pad,
            width: max(panel.frame.width - pad * 2, 0),
            height: max(panel.frame.height - pad, 0)
        )
        let hoverRect = islandFrame.insetBy(dx: -8, dy: -6)
        if hoverRect.contains(location) {
            collapseWork?.cancel()
            if session.mode != .expanded {
                setMode(.expanded)
            }
        } else if session.mode == .expanded {
            collapseWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.setMode(.collapsed)
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
        }
        updateMousePassthrough()
    }

    /// The blur margin is part of the panel, and hit testing alone still leaves
    /// that window in front of the apps underneath. Ignore mouse events unless
    /// the pointer is on the island itself.
    private func updateMousePassthrough() {
        guard let panel else { return }
        let pad = NotchMetrics.blurPad
        let islandFrame = CGRect(
            x: panel.frame.minX + pad,
            y: panel.frame.minY + pad,
            width: max(panel.frame.width - pad * 2, 0),
            height: max(panel.frame.height - pad, 0)
        )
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

        current.size.width = spring(current.size.width, target.size.width, velocity: &sizeVelocity.dx, dt: dt)
        current.size.height = spring(current.size.height, target.size.height, velocity: &sizeVelocity.dy, dt: dt)
        // Keep the top edge pinned to the notch while the panel grows and shrinks.
        current.origin.x = target.midX - current.size.width / 2
        current.origin.y = target.maxY - current.size.height
        velocity = .zero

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
