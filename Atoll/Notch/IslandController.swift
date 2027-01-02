import AppKit
import QuartzCore
import SwiftUI

/// Owns the island panel and translates pointer input into mode changes.
///
/// v2 architecture: the panel is created once at the island's maximum
/// size (plus shadow room) and never resizes — morphing is entirely
/// SwiftUI's job. The controller only tracks the pointer against the
/// island rect (live animated size, written back by the view), flips
/// modes, and keeps mouse events passing through the transparent part
/// of the panel.
@MainActor
final class IslandController {
    private let store: BoardStore
    private let presentation: IslandPresentation
    private var panel: NSPanel?
    private var hosting: IslandHostingView?
    private var mouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var clickMonitor: Any?
    private var localClickMonitor: Any?
    private var scrollMonitor: Any?
    private var localScrollMonitor: Any?
    private var desktopVisible = false
    private var visibilityWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var alertWork: DispatchWorkItem?
    private var scrollAccumulator: CGFloat = 0
    private var lastScrollSwitch: CFTimeInterval = 0
    private var restoreHoverAfterAlert = false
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
        syncSizes()

        let frame = presentation.metrics.panelFrame()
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
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenNone]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        // Transparent until the pointer is actually on the island.
        panel.ignoresMouseEvents = true

        let hosting = IslandHostingView(rootView: makeView())
        hosting.sizingOptions = []
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.masksToBounds = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.layer?.isOpaque = false
        hosting.islandSize = presentation.currentSize
        panel.contentView = hosting

        self.panel = panel
        self.hosting = hosting

        // Hit rect and passthrough follow the live shape size, including
        // morphs under a stationary pointer (no mouseMoved fires then).
        presentation.onCurrentSizeChange = { [weak self] size in
            self?.hosting?.islandSize = size
            self?.updateMousePassthrough()
        }

        installMonitors()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.spaceChanged() }
            }
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.spaceChanged() }
            }
        }
        refreshVisibility()
        // If the pointer is already resting on the notch at launch, no
        // mouseMoved will arrive to say so.
        handlePointer()
        _ = store.addListener { [weak self] _ in
            Task { @MainActor in
                // Counts move the peek target size; SwiftUI springs the
                // shape to the new size. Panel untouched.
                self?.syncSizes()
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

    private func spaceChanged() {
        refreshVisibility()
        // WindowServer may still list the outgoing Space during the transition.
        visibilityWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshVisibility() }
        visibilityWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }

    private func refreshVisibility() {
        guard let panel, let primary = NSScreen.screens.first else { return }
        let metrics = presentation.metrics
        let screen = IslandVisibility.quartzRect(metrics.screenFrame, primaryTop: primary.frame.maxY)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let fullScreen = windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
            return IslandVisibility.coversScreen(rect, screen: screen)
        }
        let shouldShow = !fullScreen
        guard desktopVisible != shouldShow else { return }
        desktopVisible = shouldShow
        if fullScreen {
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
            cancelCollapse()
            alertWork?.cancel()
            alertWork = nil
            restoreHoverAfterAlert = false
            setMode(.collapsed)
        } else {
            panel.orderFrontRegardless()
            updateMousePassthrough()
        }
    }

    func presentStatusChange() {
        refreshVisibility()
        guard desktopVisible else { return }
        alertWork?.cancel()
        cancelCollapse()
        // A later overlapping alert must keep where the island was before
        // the first one. The island is already in the alerting size by then.
        if presentation.mode != .alerting {
            restoreHoverAfterAlert = presentation.mode == .hover
        }
        setMode(.alerting)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.presentation.mode == .alerting else { return }
            // Land where the pointer says: back to the hover breath if
            // the alert interrupted a hover and the pointer is still
            // resting there (an alert should not promote a hover into a
            // peek the user never asked for), to the peek glance if the
            // pointer is simply resting on the island, else shut.
            let restored = IslandAlertRestore.restoreMode(
                wasHovering: self.restoreHoverAfterAlert,
                pointerOverLiveIsland: self.liveIslandRect().contains(NSEvent.mouseLocation)
            )
            self.restoreHoverAfterAlert = false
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
            onSelect: onSelect
        )
    }

    /// Screen parameters changed: the one moment the fixed panel moves,
    /// instantly and without animation.
    private func reposition() {
        presentation.metrics = NotchMetrics.current(for: panel?.screen ?? NSScreen.main ?? NSScreen.screens[0])
        panel?.setFrame(presentation.metrics.panelFrame(), display: true)
        syncSizes()
        spaceChanged()
        updateMousePassthrough()
    }

    private func setMode(_ mode: IslandMode) {
        guard presentation.mode != mode else { return }
        presentation.mode = mode
        scrollAccumulator = 0
        syncSizes()
        updateMousePassthrough()
    }

    /// Recompute the pinned layer sizes and the current mode's target
    /// from store counts. Cheap arithmetic; safe on every store change.
    private func syncSizes() {
        let metrics = presentation.metrics
        let priorityCount = store.count(in: .forReview)
            + store.count(in: .inProgress)
            + store.count(in: .queued)

        presentation.peekSize = metrics.peekSize(rows: min(priorityCount, 3))
        presentation.alertSize = metrics.alertSize
        presentation.targetSize = presentation.size(for: presentation.mode)
    }

    // MARK: - Island rects (screen coordinates, AppKit bottom-left origin)

    /// Where the shape visually is right now, mid-morph included.
    private func liveIslandRect() -> CGRect {
        guard let panel else { return .zero }
        return presentation.metrics.islandRect(inPanel: panel.frame, size: presentation.currentSize)
    }

    /// Where the shape is headed for the current mode.
    private func targetIslandRect() -> CGRect {
        guard let panel else { return .zero }
        return presentation.metrics.islandRect(inPanel: panel.frame, size: presentation.targetSize)
    }

    /// Pointer-in-island test with hysteresis. The live and target rects
    /// are unioned so a morph under the pointer never drops it, and the
    /// rect is grown a little so resting near the rim does not flicker.
    /// The collapsed trigger stays tight so it does not eat menu-bar
    /// travel; hover gets a wider margin so the breath does not stutter
    /// at its edge.
    private func pointerIsOverIsland() -> Bool {
        let inset: (dx: CGFloat, dy: CGFloat)
        switch presentation.mode {
        case .collapsed:
            inset = (dx: -6, dy: -3)
        case .hover:
            inset = (dx: -10, dy: -8)
        case .peek, .alerting:
            inset = (dx: -16, dy: -12)
        }
        return liveIslandRect().union(targetIslandRect())
            .insetBy(dx: inset.dx, dy: inset.dy)
            .contains(NSEvent.mouseLocation)
    }

    // MARK: - Monitors

    private func installMonitors() {
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.handlePointer()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor in
                self?.handlePointer()
            }
            return event
        }
        // Clicking the collapsed/hover island opens peek. A monitor (not
        // a SwiftUI gesture) because the compact layer is hit-test
        // transparent and the panel may still be ignoring mouse events
        // in the instant after the pointer arrives.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.handleClick()
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            Task { @MainActor in
                self?.handleClick()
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

    private func handlePointer() {
        guard desktopVisible else { return }
        let over = pointerIsOverIsland()
        switch presentation.mode {
        case .collapsed:
            // No dwell: hover is only a breath, cheap to enter and leave,
            // so it answers the pointer immediately like Alcove's.
            if over {
                setMode(.hover)
            }
        case .hover:
            if !over {
                setMode(.collapsed)
            }
        case .peek:
            if over {
                cancelCollapse()
            } else {
                scheduleCollapse()
            }
        case .alerting:
            // Keep the banner up even if the pointer is on the island.
            // Where it lands afterwards is decided by the alert's own
            // timer, from the pointer position then.
            break
        }
        updateMousePassthrough()
    }

    private func handleClick() {
        guard desktopVisible else { return }
        guard presentation.mode == .collapsed || presentation.mode == .hover else { return }
        guard pointerIsOverIsland() else { return }
        cancelCollapse()
        setMode(.peek)
    }

    /// Pull down to open, push up to step back, Alcove-style:
    /// hover → peek on a downward pull, peek → hover on an upward push
    /// (the pointer is still on the island, so it lands in the hover
    /// breath, and leaving from there collapses fully).
    ///
    /// Sign convention: with natural scrolling on
    /// (`isDirectionInvertedFromDevice`), fingers moving down report a
    /// positive `scrollingDeltaY`; with it off, a downward wheel/finger
    /// motion reports negative. Normalising by the inversion flag gives a
    /// gesture delta where positive always means "fingers/wheel moved
    /// down" — the pull that opens — regardless of the system setting.
    private func handleScroll(
        deltaY: CGFloat,
        directionInverted: Bool,
        precise: Bool,
        momentum: Bool,
        ended: Bool
    ) {
        guard desktopVisible else { return }
        if ended {
            scrollAccumulator = 0
            return
        }
        guard presentation.mode == .hover
            || presentation.mode == .peek else { return }
        guard pointerIsOverIsland() else {
            scrollAccumulator = 0
            return
        }
        // Peek has no scrollable content, so the whole island accepts
        // the gesture in either direction.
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
        case .hover where scrollAccumulator >= 24:
            lastScrollSwitch = now
            cancelCollapse()
            setMode(.peek)
        case .peek where scrollAccumulator <= -36:
            lastScrollSwitch = now
            cancelCollapse()
            setMode(.hover)
        default:
            break
        }
    }

    private func cancelCollapse() {
        collapseWork?.cancel()
        collapseWork = nil
    }

    private func scheduleCollapse() {
        guard collapseWork == nil else { return }
        let delay: TimeInterval = 0.35
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.collapseWork = nil
            guard self.presentation.mode == .peek else { return }
            guard !self.pointerIsOverIsland() else { return }
            self.setMode(.collapsed)
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Most of the fixed panel is transparent shadow room. Ignore mouse
    /// events unless the pointer is on the island, so clicks land on the
    /// apps underneath. The live∪target rect is used (not just the live
    /// shape) so a morph growing over a stationary pointer enables
    /// events before it arrives — peek buttons must be clickable the
    /// moment they fade in. The hosting view's hit test still restricts
    /// actual hits to the live shape.
    private func updateMousePassthrough() {
        guard desktopVisible, let panel else { return }
        let rect = liveIslandRect().union(targetIslandRect()).insetBy(dx: -2, dy: -2)
        let ignores = !rect.contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents != ignores {
            panel.ignoresMouseEvents = ignores
        }
    }
}

enum IslandVisibility {
    // Quartz measures down from the primary display's top, including on secondary displays.
    static func quartzRect(_ frame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }

    /// A desktop window can fill everything below the menu bar or notch.
    /// Only a window that also covers the top edge counts as fullscreen.
    static func coversScreen(_ window: CGRect, screen: CGRect) -> Bool {
        abs(window.minX - screen.minX) <= 1 && abs(window.maxX - screen.maxX) <= 1
            && abs(window.minY - screen.minY) <= 1 && abs(window.maxY - screen.maxY) <= 1
    }
}

enum IslandAlertRestore {
    /// After an alert: an interrupted hover returns to hover while the
    /// pointer still rests on the island; otherwise a pointer resting on
    /// the island gets the peek glance, and no pointer means fully shut.
    static func restoreMode(
        wasHovering: Bool = false,
        pointerOverLiveIsland: Bool
    ) -> IslandMode {
        if wasHovering {
            return pointerOverLiveIsland ? .hover : .collapsed
        }
        return pointerOverLiveIsland ? .peek : .collapsed
    }

    /// Whether the island stays open at all after the alert (peek and
    /// hover count).
    static func shouldExpand(
        wasHovering: Bool = false,
        pointerOverLiveIsland: Bool
    ) -> Bool {
        restoreMode(
            wasHovering: wasHovering,
            pointerOverLiveIsland: pointerOverLiveIsland
        ) != .collapsed
    }
}

final class IslandHostingView: NSHostingView<IslandView> {
    /// Live island shape size, fed by the view's geometry reports via the
    /// controller. The island is top-centred in the panel, so this plus
    /// the view bounds fully determines the hit rect.
    var islandSize: CGSize = .zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // hitTest receives the point in the unflipped superview space.
        // Convert into this flipped hosting view, where the island hangs
        // from y = 0. Only the live shape is hittable — the transparent
        // shadow margin must not eat clicks meant for windows underneath.
        // Using the live (animating) size means the clickable area
        // follows the visual shape through a morph.
        let local = convert(point, from: superview)
        let rect = CGRect(
            x: (bounds.width - islandSize.width) / 2,
            y: 0,
            width: islandSize.width,
            height: islandSize.height
        )
        guard rect.contains(local) else { return nil }
        return super.hitTest(point)
    }
}
