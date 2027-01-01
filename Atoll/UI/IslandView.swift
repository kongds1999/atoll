import AppKit
import SwiftUI

enum IslandMode: Equatable, Hashable {
    case collapsed
    /// Pointer is on the notch: the island breathes out slightly around
    /// it and the active count fades into the right wing. Click or pull
    /// down to reach peek.
    case hover
    /// The island's only open page: a compact priority glance. The full
    /// board lives in the main window — an in-island copy of it was
    /// cramped and duplicated the main page, so v3 removed it.
    case peek
    case alerting
}

/// The notch island, v2 architecture.
///
/// The panel is fixed at the island's maximum size and never resizes.
/// All morphing happens here: one `IslandChromeShape` whose frame and
/// corner radii spring between per-mode target sizes, pinned to the top
/// of the panel so the top edge stays flush with the screen. Content
/// layers are each pinned to their mode's size and clipped by the shape,
/// cross-fading in place — text never scales and never relayouts
/// mid-morph. (Fixed panel + in-SwiftUI morph is the DynamicNotchKit /
/// NotchKit approach; implemented locally, no dependency added.)
struct IslandView: View {
    @Bindable var store: BoardStore
    @Bindable var presentation: IslandPresentation
    var onOpenBoard: () -> Void
    var onSelect: (BoardTask) -> Void

    private var mode: IslandMode { presentation.mode }
    private var metrics: NotchMetrics { presentation.metrics }

    /// Shape size for the current mode. Animating this frame (plus the
    /// radii) with one spring is the entire morph.
    private var shapeSize: CGSize {
        let size = presentation.targetSize
        return size.width > 1 && size.height > 1 ? size : metrics.collapsedSize
    }

    /// Opening is a touch springier; settling back to the notch is
    /// quicker and overshoots less past the housing.
    private var islandSpring: Animation {
        switch mode {
        case .collapsed, .hover:
            return .interactiveSpring(response: 0.32, dampingFraction: 0.9)
        case .peek, .alerting:
            return .interactiveSpring(response: 0.38, dampingFraction: 0.82)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            chrome
            contentLayers
                .frame(width: shapeSize.width, height: shapeSize.height, alignment: .top)
                .clipShape(chromeShape)
        }
        .frame(width: shapeSize.width, height: shapeSize.height, alignment: .top)
        // Report the live (animating) shape size for hit testing. The
        // view never reads currentSize back, so this does not invalidate
        // the body per frame.
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            guard abs(size.width - presentation.currentSize.width) > 0.5
                || abs(size.height - presentation.currentSize.height) > 0.5 else { return }
            presentation.currentSize = size
            presentation.onCurrentSizeChange?(size)
        }
        .animation(islandSpring, value: mode)
        .animation(islandSpring, value: shapeSize)
        // Fixed panel: island centred horizontally, flush with the top.
        // The transparent margin is shadow room only.
        .frame(width: metrics.panelSize.width, height: metrics.panelSize.height, alignment: .top)
    }

    private var chrome: some View {
        chromeShape
            .fill(Color.black)
            .frame(width: shapeSize.width, height: shapeSize.height)
            .shadow(color: .black.opacity(0.35), radius: 18, x: 0, y: 6)
            .allowsHitTesting(false)
    }

    private var chromeShape: IslandChromeShape {
        IslandChromeShape(
            inverseRadius: inverseRadius,
            bottomRadius: bottomRadius
        )
    }

    /// Every mode flares into the screen's top edge with concave
    /// (inverse) corners, Alcove-style — including collapsed, which used
    /// to be a convex pill and never sat flush with the bezel. The flare
    /// grows with the island so the curl stays proportional.
    private var inverseRadius: CGFloat {
        switch mode {
        case .collapsed:
            return 8
        case .hover:
            return 10
        case .peek, .alerting:
            return NotchMetrics.inverseRadius
        }
    }

    private var bottomRadius: CGFloat {
        switch mode {
        case .collapsed:
            return 14
        case .hover:
            return 16
        case .peek:
            return NotchMetrics.peekBottomRadius
        case .alerting:
            return 28
        }
    }

    // MARK: - Content layers

    /// Every layer stays mounted at its pinned size; only opacity and hit
    /// testing follow the mode. Incoming content waits a beat for the
    /// shape to open room for it, outgoing content leaves immediately.
    private var contentLayers: some View {
        ZStack(alignment: .top) {
            compactLayer
            openLayer(kind: .peek, size: presentation.peekSize)
            openLayer(kind: .alerting, size: presentation.alertSize)
        }
    }

    /// The compact layer is pinned at the *hover* size for both compact
    /// modes, with the status dot and count placed at fixed offsets from
    /// the island centre (wing centres, either side of the notch). The
    /// morphing shape clips it, so neither element drifts while the
    /// island breathes — only the count's opacity follows the mode.
    private var compactLayer: some View {
        let active = mode == .collapsed || mode == .hover
        return compactBody
            .frame(width: metrics.hoverSize.width, height: metrics.hoverSize.height)
            .opacity(active ? 1 : 0)
            .animation(layerFade(active: active), value: mode)
            .allowsHitTesting(false)
    }

    private func openLayer(kind: IslandMode, size: CGSize) -> some View {
        let active = mode == kind
        return openIsland(kind: kind)
            .frame(width: size.width, height: size.height, alignment: .top)
            .opacity(active ? 1 : 0)
            .animation(layerFade(active: active), value: mode)
            .allowsHitTesting(active)
    }

    private func layerFade(active: Bool) -> Animation {
        active
            ? .easeOut(duration: 0.18).delay(0.05)
            : .easeOut(duration: 0.12)
    }

    /// Collapsed shows only the status dot in the left wing; the right
    /// wing stays empty until hover fades the active count in. No title,
    /// no number at rest — the island is barely wider than the notch.
    private var compactBody: some View {
        let size = metrics.hoverSize
        let wingCentre = metrics.notchWidth / 2 + NotchMetrics.compactWing / 2
        // Vertically centred on the collapsed island (the notch housing),
        // not the taller hover shape, so nothing moves as it breathes.
        let centreY = metrics.collapsedSize.height / 2
        return ZStack(alignment: .topLeading) {
            statusDot
                .position(x: size.width / 2 - wingCentre, y: centreY)
            Text("\(store.activeCount)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))
                .monospacedDigit()
                .position(x: size.width / 2 + wingCentre, y: centreY)
                .opacity(mode == .hover ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: mode)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func openIsland(kind: IslandMode) -> some View {
        // No background tap target: peek is the island's only page, so
        // tapping empty space does nothing — rows and the open-board
        // button are the actions, swipe up or leaving dismisses.
        VStack(alignment: .leading, spacing: kind == .alerting ? 8 : NotchMetrics.peekSpacing) {
            if kind == .peek {
                peekHeader
                peekBody
            } else {
                alertHeader
                alertBody
            }
        }
        .padding(.horizontal, NotchMetrics.inverseRadius + (kind == .peek ? NotchMetrics.peekHorizontalInset : 14))
        // Single top inset: below the camera housing, counted once in
        // the geometry sizes as well, so header and shape agree.
        .padding(.top, metrics.topInset)
        .padding(.bottom, kind == .peek ? NotchMetrics.peekBottomInset : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var alertHeader: some View {
        HStack(spacing: 8) {
            statusDot
            Text("Atoll")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text(alertSummary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
    }

    private var peekHeader: some View {
        HStack(spacing: 8) {
            Text("Atoll")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            Text(glanceSummary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(action: onOpenBoard) {
                HStack(spacing: 3) {
                    Text("打开看板")
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Color.white.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(height: NotchMetrics.peekHeaderHeight)
    }

    private var peekBody: some View {
        let tasks = priorityTasks
        return VStack(spacing: NotchMetrics.peekSpacing) {
            VStack(spacing: 0) {
                if tasks.isEmpty {
                    Text(store.tasks.isEmpty ? "还没有任务" : "暂无待处理任务")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.horizontal, NotchMetrics.peekListHorizontalInset)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: NotchMetrics.peekRowHeight)
                } else {
                    ForEach(tasks) { task in
                        Button {
                            onSelect(task)
                        } label: {
                            PeekTaskRow(task: task)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) {
                            if task.id != tasks.last?.id {
                                Color.white.opacity(0.16)
                                    .frame(height: 0.5)
                                    .padding(.horizontal, NotchMetrics.peekListHorizontalInset)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, NotchMetrics.peekListVerticalInset)
            .background(Color.white.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                Text("共 \(store.tasks.count) 个任务")
                    .monospacedDigit()
                Spacer()
                Text("上滑收起")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.42))
            .frame(height: NotchMetrics.peekFooterHeight)
        }
    }

    /// Review first, then running, then queued — the tasks a glance at the
    /// notch should surface. Mirrors the row cap in NotchMetrics.peekSize.
    private let peekOrder: [TaskStatus] = [.forReview, .inProgress, .queued]

    private var priorityTasks: [BoardTask] {
        let ordered = peekOrder
            .flatMap { store.tasks(in: $0) }
        return Array(ordered.prefix(3))
    }

    private var alertBody: some View {
        HStack(alignment: .top, spacing: 10) {
            if let task = highlightedTask, let session = task.session {
                AgentIconView(source: session.source, size: 22)
            } else {
                statusDot
                    .padding(.top, 6)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let event = store.highlightedEvent {
                    Text(event.announcementHeadline(for: highlightedTask))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                if let task = highlightedTask {
                    if !task.progress.isEmpty {
                        Text(task.progress)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        StatusDot(status: task.status)
                        Text(task.status.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        if let session = task.session {
                            Text("·")
                                .foregroundStyle(.white.opacity(0.3))
                            Text(session.source.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var statusDot: some View {
        Circle()
            .fill(store.count(in: .inProgress) > 0 ? Color.blue : Color.white.opacity(0.35))
            .frame(width: 7, height: 7)
    }

    private var highlightedTask: BoardTask? {
        guard let event = store.highlightedEvent else { return nil }
        return store.tasks.first { $0.id == event.taskID }
    }

    private var alertSummary: String {
        if store.count(in: .forReview) > 0 {
            return "\(store.count(in: .forReview)) 待审阅"
        }
        if store.count(in: .inProgress) > 0 {
            return "\(store.count(in: .inProgress)) 进行中"
        }
        return "Atoll"
    }

    private var glanceSummary: String {
        let parts = peekOrder.compactMap { status -> String? in
            let count = store.count(in: status)
            return count > 0 ? "\(count) \(status.subtitle)" : nil
        }
        if parts.isEmpty {
            return "\(store.tasks.count) 个任务"
        }
        return parts.joined(separator: " · ")
    }
}

private struct PeekTaskRow: View {
    var task: BoardTask
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            StatusDot(status: task.status)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(task.displayNumber)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
                .monospacedDigit()
                .fixedSize()
            ZStack {
                if let session = task.session {
                    AgentIconView(source: session.source, size: 15)
                }
            }
            .frame(width: 15, height: 15)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(hovering ? 0.85 : 0.35))
        }
        .padding(.horizontal, NotchMetrics.peekListHorizontalInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: NotchMetrics.peekRowHeight)
        .background(Color.white.opacity(hovering ? 0.08 : 0))
        .onHover { hovering = $0 }
    }

    private var subtitle: String {
        if !task.progress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return task.progress
        }
        return task.status == .done ? "已完成" : task.status.subtitle
    }
}

/// The island silhouette: concave (inverse) top corners flaring into
/// the screen's top edge, convex bottom corners. Every mode uses this
/// one shape — collapsed is the same silhouette at a smaller size and
/// flare, which is what lets the morph read as one object changing form.
/// At the smallest size (about 272x42, inverse 8, bottom 14) the clamps
/// below keep the vertical edge positive (42 - 8 - 14 = 20), so the
/// path never self-intersects.
struct IslandChromeShape: Shape {
    var inverseRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(inverseRadius, bottomRadius) }
        set {
            inverseRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let inverse = min(max(inverseRadius, 0), rect.width / 4, rect.height / 3)

        let bottom = min(max(bottomRadius, 0), (rect.width - inverse * 2) / 2, rect.height - inverse)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.minX + inverse, y: rect.minY + inverse),
            control1: CGPoint(x: rect.minX + inverse * 0.55, y: rect.minY),
            control2: CGPoint(x: rect.minX + inverse, y: rect.minY + inverse * 0.45)
        )
        path.addLine(to: CGPoint(x: rect.minX + inverse, y: rect.maxY - bottom))
        path.addCurve(
            to: CGPoint(x: rect.minX + inverse + bottom, y: rect.maxY),
            control1: CGPoint(x: rect.minX + inverse, y: rect.maxY - bottom * 0.45),
            control2: CGPoint(x: rect.minX + inverse + bottom * 0.45, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - inverse - bottom, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.maxX - inverse, y: rect.maxY - bottom),
            control1: CGPoint(x: rect.maxX - inverse - bottom * 0.45, y: rect.maxY),
            control2: CGPoint(x: rect.maxX - inverse, y: rect.maxY - bottom * 0.45)
        )
        path.addLine(to: CGPoint(x: rect.maxX - inverse, y: rect.minY + inverse))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.maxX - inverse, y: rect.minY + inverse * 0.45),
            control2: CGPoint(x: rect.maxX - inverse * 0.55, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}
