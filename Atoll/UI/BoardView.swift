import SwiftUI

struct BoardView: View {
    @Bindable var store: BoardStore
    @State private var showingComposer = false
    @State private var query = ""

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            HStack(spacing: 0) {
                board
                if store.selectedTask != nil {
                    Divider()
                    TaskDetailView(store: store)
                        .frame(width: 300)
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
        }
        .sheet(isPresented: $showingComposer) {
            ComposerView(store: store, isPresented: $showingComposer)
        }
        .searchable(text: $query, prompt: "搜索编号、标题或会话")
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
            Section("最近变更") {
                if store.events.isEmpty {
                    Text("还没有状态变化")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.events.prefix(8)) { event in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.message)
                                .font(.system(size: 12, weight: .medium))
                            Text(event.createdAt.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 168, ideal: 180)
    }

    private var board: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 8
            let padding: CGFloat = 10
            let columnWidth: CGFloat = 158
            let contentWidth = padding * 2 + columnWidth * 5 + spacing * 4
            ScrollView(.horizontal, showsIndicators: contentWidth > proxy.size.width + 1) {
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(TaskStatus.boardOrder) { status in
                        ColumnView(
                            status: status,
                            tasks: filtered(store.tasks(in: status)),
                            selectedID: store.selectedTaskID,
                            width: columnWidth,
                            onSelect: { store.selectedTaskID = $0.id },
                            onMove: { task, next in
                                _ = try? store.move(id: task.id, to: next)
                            }
                        )
                    }
                }
                .padding(padding)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func filtered(_ tasks: [BoardTask]) -> [BoardTask] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return tasks }
        return tasks.filter { task in
            task.displayNumber.localizedCaseInsensitiveContains(needle)
                || task.title.localizedCaseInsensitiveContains(needle)
                || (task.session?.id.localizedCaseInsensitiveContains(needle) ?? false)
                || (task.session?.title.localizedCaseInsensitiveContains(needle) ?? false)
        }
    }
}

private struct ColumnView: View {
    var status: TaskStatus
    var tasks: [BoardTask]
    var selectedID: UUID?
    var width: CGFloat
    var onSelect: (BoardTask) -> Void
    var onMove: (BoardTask, TaskStatus) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                StatusDot(status: status)
                Text(status.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                EmptyView()
                Spacer()
                Text("\(tasks.count)")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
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
                            TaskCardView(task: task, selected: task.id == selectedID)
                                .onTapGesture { onSelect(task) }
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
        }
        .padding(10)
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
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
            if let session = task.session {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 9, weight: .semibold))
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
            Divider()
            Text("绑定 Agent 会话")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Picker("来源", selection: $source) {
                ForEach(SessionSource.allCases, id: \.self) { item in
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
            let task = try store.create(TaskDraft(title: title, progress: progress, status: .queued, session: session))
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
