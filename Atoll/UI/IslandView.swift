import AppKit
import SwiftUI

enum IslandMode: Equatable, Hashable {
    case collapsed
    /// Pointer is on the notch: the island breathes out slightly around
    /// it, content unchanged. Click or pull down to reach peek.
    case hover
    case peek
    case alerting
    case expanded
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
    var onExpand: () -> Void = {}
    var onCollapseToPeek: () -> Void = {}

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
        case .peek, .alerting, .expanded:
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
            bottomRadius: bottomRadius,
            topRadius: topRadius
        )
    }

    private var inverseRadius: CGFloat {
        switch mode {
        case .collapsed:
            return 0
        case .hover:
            // Slight flare into the top edge, so the hover island reads
            // as connected to the notch rather than a floating pill.
            return 12
        case .peek, .alerting, .expanded:
            return NotchMetrics.inverseRadius
        }
    }

    private var topRadius: CGFloat {
        mode == .collapsed ? metrics.collapsedSize.height / 2 : 0
    }

    private var bottomRadius: CGFloat {
        switch mode {
        case .collapsed:
            return metrics.collapsedSize.height / 2
        case .hover:
            return 18
        case .peek:
            return 32
        case .alerting:
            return 28
        case .expanded:
            return 38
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
            openLayer(kind: .expanded, size: presentation.expandedSize)
        }
    }

    private var compactLayer: some View {
        let active = mode == .collapsed || mode == .hover
        return collapsedBody
            .frame(width: metrics.collapsedSize.width, height: metrics.collapsedSize.height)
            // Hover grows the shape 6pt taller; dropping the wings 3pt
            // keeps them centred on the notch housing while it breathes.
            .offset(y: mode == .hover ? 3 : 0)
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

    private var collapsedBody: some View {
        Group {
            if metrics.hasPhysicalNotch {
                // Keep the status mark on the left wing and the title on the right wing.
                // The center gap matches the camera housing.
                HStack(spacing: 0) {
                    statusDot
                        .frame(width: metrics.collapsedLeftSlot, alignment: .leading)
                    Color.clear
                        .frame(width: metrics.notchWidth)
                    HStack(spacing: 6) {
                        Text(collapsedTitle)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(store.activeCount)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                            .monospacedDigit()
                    }
                    .frame(width: metrics.collapsedRightSlot, alignment: .leading)
                }
                .padding(.horizontal, 12)
            } else {
                HStack(spacing: 8) {
                    statusDot
                    Text(collapsedTitle)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                    Spacer(minLength: 6)
                    Text("\(store.activeCount)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                        .monospacedDigit()
                }
                .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openIsland(kind: IslandMode) -> some View {
        ZStack(alignment: .topLeading) {
            if kind == .peek {
                // Whole-peek click target behind the content: rows and
                // buttons sit above it and keep their own actions.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { onExpand() }
            }
            VStack(alignment: .leading, spacing: kind == .alerting ? 8 : 10) {
                header(kind: kind)
                if kind == .peek {
                    peekBody
                }
                if kind == .alerting {
                    alertBody
                }
                if kind == .expanded {
                    expandedBody
                }
            }
        }
        .padding(.horizontal, NotchMetrics.inverseRadius + (kind == .expanded ? 12 : 14))
        // Single top inset: below the camera housing, counted once in
        // the geometry sizes as well, so header and shape agree.
        .padding(.top, metrics.topInset)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func header(kind: IslandMode) -> some View {
        HStack(spacing: 8) {
            statusDot
            Text("Atoll")
                .font(.system(size: kind == .expanded ? 13 : 12, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text(kind == .alerting ? collapsedTitle : glanceSummary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
            if kind == .expanded {
                Button(action: onCollapseToPeek) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .help("收起为一览")
            }
            if kind == .peek || kind == .expanded {
                Button(action: onOpenBoard) {
                    Text("打开看板")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        // 26pt row: the buttons set the height, and NotchMetrics sizes
        // the open modes around exactly this.
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
    }

    /// Alcove-style glance: a few priority rows under the notch, nothing
    /// more. Tapping the empty area (or scrolling down) opens the board;
    /// rows and buttons keep their own actions.
    private var peekBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if priorityTasks.isEmpty {
                Text("还没有任务")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                ForEach(priorityTasks) { task in
                    Button {
                        onSelect(task)
                    } label: {
                        PeekTaskRow(task: task)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                Text("点击展开看板 · 向下滑动展开")
                Spacer(minLength: 8)
                Text("\(store.tasks.count) 个任务")
                    .monospacedDigit()
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.42))
            .padding(.horizontal, 2)
            .frame(minHeight: 16)
        }
    }

    /// Review first, then running, then queued — the tasks a glance at the
    /// notch should surface. Mirrors the row cap in NotchMetrics.peekSize.
    private var priorityTasks: [BoardTask] {
        let ordered = [TaskStatus.forReview, .inProgress, .queued]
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

    private var expandedBody: some View {
        let columns = islandColumns
        return Group {
            if store.tasks.isEmpty {
                Text("还没有任务")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(columns.open) { status in
                        IslandColumnView(
                            status: status,
                            tasks: store.tasks(in: status),
                            onSelect: onSelect
                        )
                    }
                    if !columns.empty.isEmpty {
                        IslandEmptyColumnStack(statuses: columns.empty)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var islandColumns: (open: [TaskStatus], empty: [TaskStatus]) {
        BoardColumns.islandSplit(count: store.count(in:))
    }

    private var highlightedTask: BoardTask? {
        guard let event = store.highlightedEvent else { return nil }
        return store.tasks.first { $0.id == event.taskID }
    }

    private var collapsedTitle: String {
        if store.count(in: .forReview) > 0 {
            return "\(store.count(in: .forReview)) 待审阅"
        }
        if store.count(in: .inProgress) > 0 {
            return "\(store.count(in: .inProgress)) 进行中"
        }
        return "Atoll"
    }

    private var glanceSummary: String {
        var parts: [String] = []
        if store.count(in: .inProgress) > 0 {
            parts.append("\(store.count(in: .inProgress)) 进行中")
        }
        if store.count(in: .forReview) > 0 {
            parts.append("\(store.count(in: .forReview)) 待审阅")
        }
        if store.count(in: .queued) > 0 {
            parts.append("\(store.count(in: .queued)) 排队")
        }
        if parts.isEmpty {
            return "\(store.tasks.count) 个任务"
        }
        return parts.joined(separator: " · ")
    }
}

private struct PeekTaskRow: View {
    var task: BoardTask

    var body: some View {
        HStack(spacing: 8) {
            StatusDot(status: task.status)
            Text(task.displayNumber)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
                .monospacedDigit()
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let session = task.session {
                AgentIconView(source: session.source, size: 15)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
    }

    private var subtitle: String {
        if !task.progress.isEmpty { return task.progress }
        if let session = task.session { return session.source.title }
        return task.status.title
    }
}

private struct IslandColumnView: View {
    var status: TaskStatus
    var tasks: [BoardTask]
    var onSelect: (BoardTask) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                StatusDot(status: status)
                Text(status.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(tasks.count)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .monospacedDigit()
            }
            .padding(.horizontal, 2)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(tasks) { task in
                        Button {
                            onSelect(task)
                        } label: {
                            IslandTaskCard(task: task)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.automatic)
            .atollOverlayScrollers()
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct IslandEmptyColumnStack: View {
    var statuses: [TaskStatus]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(statuses) { status in
                HStack(spacing: 6) {
                    StatusDot(status: status)
                    Text(status.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 6)
                    Text("0")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.4))
                        .monospacedDigit()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .frame(width: 124, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(width: 124, alignment: .top)
    }
}

private struct IslandTaskCard: View {
    var task: BoardTask

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(task.displayNumber)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .monospacedDigit()
                Spacer(minLength: 4)
                StatusDot(status: task.status)
            }
            Text(task.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !task.progress.isEmpty {
                Text(task.progress)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            if let session = task.session {
                HStack(spacing: 5) {
                    AgentIconView(source: session.source, size: 13)
                    Text(session.source.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AtollTheme.color(for: task.status))
                        .lineLimit(1)
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
    }
}

struct IslandChromeShape: Shape {
    var inverseRadius: CGFloat
    var bottomRadius: CGFloat
    var topRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(inverseRadius, AnimatablePair(bottomRadius, topRadius)) }
        set {
            inverseRadius = newValue.first
            bottomRadius = newValue.second.first
            topRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let inverse = min(max(inverseRadius, 0), rect.width / 4, rect.height / 3)
        if inverse < 0.5 {
            let radius = min(max(topRadius, bottomRadius), rect.height / 2, rect.width / 2)
            return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        }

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
