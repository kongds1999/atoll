import SwiftUI

struct BoardView: View {
    @Bindable var store: BoardStore
    @Binding var visibility: NavigationSplitViewVisibility
    @State private var showingComposer = false
    @State private var query = ""
    @State private var columns = BoardColumns()
    @State private var lastSelectedTaskID: UUID?

    var body: some View {
        let matches = BoardTask.filtered(store.tasks, query: query)
        let tasks = Dictionary(grouping: matches, by: \.status)
        NavigationSplitView(columnVisibility: $visibility) {
            sidebar(tasks, roster: matches.filter(\.appearsInRoster))
        } detail: {
            board(tasks)
                .overlay(alignment: .trailing) {
                    if store.selectedTask != nil {
                        TaskDetailPanel(store: store)
                            .transition(.move(edge: .trailing))
                    }
                }
                .animation(.spring(response: 0.36, dampingFraction: 0.78), value: store.selectedTask != nil)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingComposer = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("新建任务")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    toggleDetail(in: matches)
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .help(store.selectedTask == nil ? "显示详情" : "关闭详情")
                .disabled(store.selectedTask == nil && matches.isEmpty)
            }
        }
        .searchable(text: $query, prompt: "搜索任务、进度、标签或会话")
        .sheet(isPresented: $showingComposer) {
            ComposerView(store: store, isPresented: $showingComposer)
        }
        .onAppear {
            AppRuntime.applyOverlayScrollers()
            AppRuntime.placeDetailToggleTrailing()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                AppRuntime.applyOverlayScrollers()
                AppRuntime.placeDetailToggleTrailing()
            }
        }
        .onChange(of: store.selectedTaskID, initial: true) { _, id in
            if let id { lastSelectedTaskID = id }
            DispatchQueue.main.async {
                AppRuntime.applyOverlayScrollers()
                AppRuntime.placeDetailToggleTrailing()
            }
        }
    }

    private func sidebar(_ tasks: [TaskStatus: [BoardTask]], roster: [BoardTask]) -> some View {
        List {
            ForEach(TaskStatus.boardOrder) { status in
                Button {
                    toggleColumn(status)
                } label: {
                    HStack {
                        StatusDot(status: status)
                        Text(status.title)
                        Spacer()
                        Text("\(tasks[status]?.count ?? 0)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("切换右侧「\(status.title)」列的展开或收起")
            }
            Section("Agent 名册") {
                if roster.isEmpty {
                    Text("暂无绑定的未完成任务")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(roster) { task in
                    if let session = task.session {
                        Button { store.selectedTaskID = task.id } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    AgentIconView(source: session.source, size: 15)
                                    Text(session.source.title)
                                    Spacer(minLength: 2)
                                    Text(task.displayNumber).monospacedDigit()
                                }
                                Text(task.progressSummary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(task.title + " · " + task.progressSummary)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 168, ideal: 180)
    }

    private func board(_ tasks: [TaskStatus: [BoardTask]]) -> some View {
        let groups = columns.groups(count: store.count(in:))
        return HStack(alignment: .top, spacing: 8) {
            ForEach(groups) { group in
                if group.collapsed {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(group.statuses) { status in
                            ColumnButton(status: status, count: tasks[status]?.count ?? 0, expanded: false, compact: true) {
                                toggleColumn(status)
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .frame(width: 160, alignment: .top)
                    .layoutPriority(1)
                } else if let status = group.statuses.first {
                    ColumnView(
                        status: status,
                        tasks: (tasks[status] ?? []).sorted { $0.updatedAt > $1.updatedAt },
                        selectedID: store.selectedTaskID,
                        onCollapse: { toggleColumn(status) },
                        onSelect: { store.selectedTaskID = store.selectedTaskID == $0.id ? nil : $0.id },
                        onMove: { task, next in
                            _ = try? store.move(id: task.id, to: next)
                        }
                    )
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor))
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: groups)
    }

    private func toggleColumn(_ status: TaskStatus) {
        columns.toggle(status, count: store.count(in: status))
    }

    private func toggleDetail(in matches: [BoardTask]) {
        if store.selectedTask != nil {
            store.selectedTaskID = nil
        } else {
            let last = matches.first { $0.id == lastSelectedTaskID }
            store.selectedTaskID = (last ?? matches.first)?.id
        }
    }
}

extension BoardTask {
    var appearsInRoster: Bool { session != nil && !status.isTerminal }

    static func filtered(_ tasks: [BoardTask], query: String) -> [BoardTask] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return tasks }
        return tasks.filter { task in
            task.displayNumber.localizedCaseInsensitiveContains(needle)
                || task.title.localizedCaseInsensitiveContains(needle)
                || (task.session?.id.localizedCaseInsensitiveContains(needle) ?? false)
                || (task.session?.title.localizedCaseInsensitiveContains(needle) ?? false)
                || task.progress.localizedCaseInsensitiveContains(needle)
                || task.labels.contains { $0.localizedCaseInsensitiveContains(needle) }
                || task.detail.localizedCaseInsensitiveContains(needle)
        }
    }
}

private struct ColumnButton: View {
    let status: TaskStatus
    let count: Int
    let expanded: Bool
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .frame(width: 10)
                StatusDot(status: status)
                Text(status.title)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("\(count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: 22)
            .padding(.horizontal, compact ? 10 : 0)
            .padding(.vertical, compact ? 6 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? "已展开" : "已收起")
        .help((expanded ? "收起 " : "展开 ") + status.title)
    }
}

private struct ColumnView: View {
    var status: TaskStatus
    var tasks: [BoardTask]
    var selectedID: UUID?
    var onCollapse: () -> Void
    var onSelect: (BoardTask) -> Void
    var onMove: (BoardTask, TaskStatus) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ColumnButton(status: status, count: tasks.count, expanded: true, action: onCollapse)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 4)

            ScrollView {
                LazyVStack(spacing: 8) {
                    if tasks.isEmpty {
                        Text("空")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, minHeight: 72)
                    } else {
                        ForEach(tasks) { task in
                            Button { onSelect(task) } label: {
                                TaskCardView(task: task, selected: task.id == selectedID)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                ForEach(TaskStatus.boardOrder) { next in
                                    if next != task.status {
                                        Button("移到 \(next.title)") {
                                            onMove(task, next)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.automatic)
            .atollOverlayScrollers()
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct TaskCardView: View {
    var task: BoardTask

    var selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                NumberBadge(text: task.displayNumber)
                Spacer()
                StatusDot(status: task.status)
            }
            Text(task.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Text(task.progressSummary)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if !task.labels.isEmpty {
                HStack(spacing: 4) {
                    ForEach(task.labels.prefix(3), id: \.self) { label in
                        Text(label)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                    if task.labels.count > 3 { Text("+\(task.labels.count - 3)") }
                }
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .help(task.labels.joined(separator: "、"))
            }
            if !task.detail.isEmpty {
                Text(task.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            if let session = task.session {
                HStack(spacing: 6) {
                    AgentIconView(source: session.source, size: 16)
                    Text(session.source.title)
                    Text(session.shortID)
                        .monospaced()
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AtollTheme.color(for: task.status))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: AtollTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AtollTheme.cardRadius, style: .continuous)
                .strokeBorder(selected ? AtollTheme.color(for: task.status).opacity(0.7) : Color.primary.opacity(0.06), lineWidth: selected ? 1.5 : 1)
        }
    }
}

private struct ComposerView: View {
    @Bindable var store: BoardStore
    @Binding var isPresented: Bool
    @State private var title = ""
    @State private var progress = ""
    @State private var detail = ""
    @State private var sessionID = ""
    @State private var sessionTitle = ""
    @State private var sessionURL = ""
    @State private var source: SessionSource = .grokBuild
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("新建任务")
                .font(.system(size: 18, weight: .semibold))
            TextField("标题", text: $title)
            TextField("当前进度（一句话）", text: $progress)
            TextField("备注", text: $detail, axis: .vertical)
                .lineLimit(3...6)
            Divider()
            Text("绑定 Agent 会话")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Picker("来源", selection: $source) {
                ForEach(SessionSource.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            TextField("会话 ID，例如 bc-…", text: $sessionID)
            TextField("会话标题", text: $sessionTitle)
            TextField("会话链接", text: $sessionURL)
            if let error {
                Text(error).foregroundStyle(.red).font(.system(size: 12))
            }
            HStack {
                Spacer()
                Button("取消") { isPresented = false }
                Button("创建") { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 420)
    }

    private func create() {
        var session: AgentSession?
        let trimmedID = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedID.isEmpty {
            session = AgentSession(
                id: trimmedID,
                title: sessionTitle.isEmpty ? trimmedID : sessionTitle,
                source: source,
                url: sessionURL.isEmpty ? defaultURL(for: trimmedID) : sessionURL,
                status: "linked",
                lastActivityAt: Date()
            )
        }
        do {
            let task = try store.create(TaskDraft(title: title, detail: detail, progress: progress, status: .queued, session: session))
            store.selectedTaskID = task.id
            isPresented = false
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func defaultURL(for id: String) -> String? {
        if source == .grokBuild, id.hasPrefix("bc-") {
            return "https://cursor.com/agents/\(id)"
        }
        return nil
    }
}
