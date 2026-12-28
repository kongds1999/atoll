import SwiftUI

enum IslandMode: Equatable {
    case collapsed
    case alerting
    case expanded
}

struct IslandView: View {
    @Bindable var store: BoardStore
    @Bindable var presentation: IslandPresentation
    var onOpenBoard: () -> Void
    var onSelect: (BoardTask) -> Void

    private var mode: IslandMode { presentation.layoutMode }
    private var metrics: NotchMetrics { presentation.metrics }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                if presentation.compactReveal > 0.01 {
                    compactIsland
                        .frame(
                            width: metrics.collapsedSize.width,
                            height: metrics.collapsedSize.height
                        )
                        .frame(maxWidth: .infinity, alignment: .top)
                        .opacity(presentation.compactReveal)
                }
                if mode != .collapsed, presentation.contentReveal > 0.01 {
                    openIsland
                        .frame(
                            width: max(presentation.layoutSize.width, 1),
                            height: max(presentation.layoutSize.height, 1),
                            alignment: .top
                        )
                        .scaleEffect(contentScale(in: geo.size), anchor: .top)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                        .opacity(presentation.contentReveal)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .clipped()
            .background(OverlaySurface(cornerRadius: presentation.cornerRadius))
            .clipShape(RoundedRectangle(cornerRadius: presentation.cornerRadius, style: .continuous))
            .shadow(
                color: .black.opacity(metrics.hasPhysicalNotch ? 0 : 0.18),
                radius: presentation.shadowRadius,
                y: presentation.shadowY
            )
        }
        .animation(.easeOut(duration: 0.18), value: store.highlightedEvent?.id)
    }

    private func contentScale(in size: CGSize) -> CGFloat {
        let layout = presentation.layoutSize
        let widthScale = size.width / max(layout.width, 1)
        let heightScale = size.height / max(layout.height, 1)
        return min(1, max(0.18, min(widthScale, heightScale)))
    }

    private var compactIsland: some View {
        HStack(spacing: 8) {
            statusDot
            Text(collapsedTitle)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var openIsland: some View {
        VStack(alignment: .leading, spacing: mode == .alerting ? 8 : 10) {
            header
            if mode == .alerting {
                alertBody
            }
            if mode == .expanded {
                expandedBody
            }
        }
        .padding(.horizontal, mode == .expanded ? 12 : 14)
        .padding(.top, mode == .expanded ? 10 : 10)
        .padding(.bottom, mode == .expanded ? 12 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 8) {
            statusDot
            Text("Atoll")
                .font(.system(size: mode == .expanded ? 13 : 12, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text(mode == .expanded ? glanceSummary : collapsedTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
            if mode == .expanded {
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
        .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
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
        var open: [TaskStatus] = []
        var empty: [TaskStatus] = []
        for status in TaskStatus.boardOrder {
            if store.count(in: status) == 0 {
                empty.append(status)
            } else {
                open.append(status)
            }
        }
        return (open, empty)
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
                .frame(minWidth: 118, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: true, vertical: false)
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
