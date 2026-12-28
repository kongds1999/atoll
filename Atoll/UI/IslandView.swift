import SwiftUI

enum IslandMode: Equatable {
    case collapsed
    case alerting
    case expanded
}

struct IslandView: View {
    @Bindable var store: BoardStore
    var mode: IslandMode
    var metrics: NotchMetrics
    var onOpenBoard: () -> Void
    var onSelect: (BoardTask) -> Void

    var body: some View {
        VStack(spacing: 0) {
            island
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.top, metrics.hasPhysicalNotch ? 0 : 0)
    }

    private var island: some View {
        VStack(alignment: .leading, spacing: mode == .expanded ? 12 : 0) {
            header
            if mode == .alerting, let event = store.highlightedEvent {
                alertLine(event)
            }
            if mode == .expanded {
                expandedBody
            }
        }
        .padding(.horizontal, mode == .collapsed ? 12 : 16)
        .padding(.vertical, mode == .collapsed ? 6 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(islandBackground)
        .clipShape(RoundedRectangle(cornerRadius: metrics.hasPhysicalNotch && mode == .collapsed ? 12 : AtollTheme.islandRadius, style: .continuous))
        .shadow(color: .black.opacity(metrics.hasPhysicalNotch ? 0 : 0.18), radius: 16, y: 8)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: mode)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(store.count(in: .inProgress) > 0 ? Color.blue : Color.white.opacity(0.35))
                .frame(width: 7, height: 7)
            if mode == .collapsed {
                Text(collapsedTitle)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            } else {
                Text("Atoll")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(summary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(height: mode == .collapsed ? metrics.collapsedSize.height - 8 : 18)
    }

    private func alertLine(_ event: StatusEvent) -> some View {
        Text(event.message)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.top, 4)
    }

    private var expandedBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(TaskStatus.boardOrder, id: \.self) { status in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(store.count(in: status))")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(status.title)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            if store.tasks.isEmpty {
                Text("还没有任务")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(TaskStatus.boardOrder) { status in
                            let items = store.tasks(in: status)
                            if !items.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        StatusDot(status: status)
                                        Text(status.title)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.7))
                                        Text("\(items.count)")
                                            .font(.system(size: 11, weight: .medium, design: .rounded))
                                            .foregroundStyle(.white.opacity(0.4))
                                            .monospacedDigit()
                                    }
                                    ForEach(items) { task in
                                        Button {
                                            onSelect(task)
                                        } label: {
                                            HStack(spacing: 8) {
                                                if let session = task.session {
                                                    AgentIconView(source: session.source, size: 16)
                                                } else {
                                                    Color.clear.frame(width: 16, height: 16)
                                                }
                                                Text(task.displayNumber)
                                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(.white.opacity(0.55))
                                                    .monospacedDigit()
                                                Text(task.title)
                                                    .font(.system(size: 12, weight: .medium))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                                Spacer()
                                                if let session = task.session {
                                                    Text(session.source.title)
                                                        .font(.system(size: 10, weight: .medium))
                                                        .foregroundStyle(.white.opacity(0.45))
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Button(action: onOpenBoard) {
                Text("打开看板")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.12), in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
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

    private var summary: String {
        "\(store.tasks.count) 个任务 · \(store.activeCount) 活跃"
    }

    @ViewBuilder
    private var islandBackground: some View {
        if #available(macOS 26.0, *) {
            RoundedRectangle(cornerRadius: AtollTheme.islandRadius, style: .continuous)
                .fill(.black.opacity(0.82))
                .glassEffect(.regular.tint(.black.opacity(0.35)), in: .rect(cornerRadius: AtollTheme.islandRadius))
        } else {
            RoundedRectangle(cornerRadius: AtollTheme.islandRadius, style: .continuous)
                .fill(.black.opacity(0.88))
        }
    }
}
