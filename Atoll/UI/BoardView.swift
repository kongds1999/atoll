import SwiftUI

struct BoardView: View {
    @Bindable var store: BoardStore
    @State private var showingComposer = false
    @State private var query = ""
    @State private var expandedEmptyColumns: Set<TaskStatus> = []
    @State private var lastSelectedTaskID: UUID?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            ZStack(alignment: .trailing) {
                board
                if store.selectedTask != nil {
                    TaskDetailPanel(store: store)
                        .transition(.move(edge: .trailing))
                        .zIndex(1)
                }
            }
            .animation(.spring(response: 0.36, dampingFraction: 0.78), value: store.selectedTaskID)
            .onExitCommand {
                store.selectedTaskID = nil
            }
            .atollOverlayEscape(isActive: store.selectedTaskID != nil) {
                store.selectedTaskID = nil
            }
            .onChange(of: store.selectedTaskID) { _, newValue in
                if let newValue {
                    lastSelectedTaskID = newValue
                }
            }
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
                Button(action: toggleDetailSidebar) {
                    Image(systemName: "sidebar.right")
                }
                .help("切换详情浮层")
                .disabled(store.tasks.isEmpty)
            }
        }
        .searchable(text: $query, prompt: "搜索编号、标题或会话")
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
        .onChange(of: store.selectedTaskID) { _, _ in
            DispatchQueue.main.async {
                AppRuntime.applyOverlayScrollers()
                AppRuntime.placeDetailToggleTrailing()
            }
        }
    }

    private var sidebar: some View {
        List {
            Section("看板") {
                ForEach(TaskStatus.boardOrder) { status in
                    HStack {
                        StatusDot(status: status)
                        Text(status.title)
                        Spacer()
                        Text("\(store.count(in: status))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 168, ideal: 180)
    }

    private var board: some View {
        GeometryReader { proxy in
            let groups = columnGroups()
            HStack(alignment: .top, spacing: 8) {
                ForEach(groups) { group in
                    if group.collapsed {
                        CompactColumnStack(statuses: group.statuses) { status in
                            expandedEmptyColumns.insert(status)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    } else if let status = group.statuses.first {
                        ColumnView(
                            status: status,
                            tasks: filtered(store.tasks(in: status)),
                            selectedID: store.selectedTaskID,
                            canCollapse: store.count(in: status) == 0,
                            onCollapse: { expandedEmptyColumns.remove(status) },
                            onSelect: { store.selectedTaskID = $0.id },
                            onMove: { task, next in
                                _ = try? store.move(id: task.id, to: next)
                            }
                        )
                    }
                }
            }
            .padding(10)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: groups.map(\.id))
            .onChange(of: store.tasks.map(\.status)) { _, _ in
                expandedEmptyColumns = expandedEmptyColumns.filter { store.count(in: $0) == 0 }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func toggleDetailSidebar() {
        if store.selectedTaskID != nil {
            store.selectedTaskID = nil
            return
        }
        if let lastSelectedTaskID, store.tasks.contains(where: { $0.id == lastSelectedTaskID }) {
            store.selectedTaskID = lastSelectedTaskID
            return
        }
        store.selectedTaskID = store.tasks.first?.id
    }

    private func isCollapsed(_ status: TaskStatus) -> Bool {
        store.count(in: status) == 0 && !expandedEmptyColumns.contains(status)
    }

    private func columnGroups() -> [BoardColumnGroup] {
        var groups: [BoardColumnGroup] = []
        var collapsedEmpty: [TaskStatus] = []
        for status in TaskStatus.boardOrder {
            if isCollapsed(status) {
                collapsedEmpty.append(status)
            } else {
                groups.append(BoardColumnGroup(statuses: [status], collapsed: false))
            }
        }
        if !collapsedEmpty.isEmpty {
            groups.append(BoardColumnGroup(statuses: collapsedEmpty, collapsed: true))
        }
        return groups
    }

    private func filtered(_ tasks: [BoardTask]) -> [BoardTask] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return tasks }
        return tasks.filter { task in
            task.displayNumber.localizedCaseInsensitiveContains(needle)
                || task.title.localizedCaseInsensitiveContains(needle)
                || (task.session?.id.localizedCaseInsensitiveContains(needle) ?? false)
                || (task.session?.title.localizedCaseInsensitiveContains(needle) ?? false)
                || task.detail.localizedCaseInsensitiveContains(needle)
        }
    }
}

private struct BoardColumnGroup: Identifiable {
    var statuses: [TaskStatus]
    var collapsed: Bool

    var id: String {
        statuses.map(\.rawValue).joined(separator: "-")
    }
}

private struct CompactColumnStack: View {
    var statuses: [TaskStatus]
    var onExpand: (TaskStatus) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(statuses) { status in
                Button {
                    onExpand(status)
                } label: {
                    HStack(spacing: 8) {
                        StatusDot(status: status)
                        Text(status.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        Text("0")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(minWidth: 136, alignment: .leading)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("展开 \(status.title)")
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct ColumnView: View {
    var status: TaskStatus
    var tasks: [BoardTask]
    var selectedID: UUID?
    var canCollapse: Bool
    var onCollapse: () -> Void
    var onSelect: (BoardTask) -> Void
    var onMove: (BoardTask, TaskStatus) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                StatusDot(status: status)
                Text(status.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(tasks.count)")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture {
                if canCollapse { onCollapse() }
            }
            .help(canCollapse ? "折叠 \(status.title)" : "")

            ScrollView {
                LazyVStack(spacing: 8) {
                    if tasks.isEmpty {
                        Text("空")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, minHeight: 72)
                    } else {
                        ForEach(tasks) { task in
                            VStack(alignment: .leading, spacing: 8) {
                                TaskCardView(task: task, selected: task.id == selectedID)
                                    .onTapGesture { onSelect(task) }
                                if task.status == .forReview {
                                    HStack(spacing: 6) {
                                        Button("批准") { onMove(task, .done) }
                                            .buttonStyle(.borderedProminent)
                                            .controlSize(.small)
                                        Button("退回") { onMove(task, .inProgress) }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                    }
                                }
                            }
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
            if !task.progress.isEmpty {
                Text(task.progress)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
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
