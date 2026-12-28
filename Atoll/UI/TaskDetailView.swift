import AppKit
import SwiftUI

struct TaskDetailView: View {
    @Bindable var store: BoardStore
    @State private var progress = ""
    @State private var detail = ""
    @State private var sessionID = ""
    @State private var sessionTitle = ""
    @State private var sessionURL = ""
    @State private var source: SessionSource = .grokBuild

    var body: some View {
        if let task = store.selectedTask {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        NumberBadge(text: task.displayNumber)
                        Spacer()
                        Text(task.status.title)
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AtollTheme.color(for: task.status).opacity(0.14), in: Capsule())
                            .foregroundStyle(AtollTheme.color(for: task.status))
                    }

                    Text(task.title)
                        .font(.system(size: 20, weight: .semibold))

                    if !task.progress.isEmpty {
                        Text(task.progress)
                            .font(.system(size: 13))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("备注")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextEditor(text: $detail)
                            .font(.system(size: 13))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 96)
                            .padding(8)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button("保存备注") { saveDetail(task) }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("状态")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Picker("状态", selection: statusBinding(task)) {
                            ForEach(TaskStatus.boardOrder) { status in
                                Text(status.title).tag(status)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        if task.status == .forReview {
                            HStack {
                                Button("批准") { _ = try? store.move(id: task.id, to: .done) }
                                    .buttonStyle(.borderedProminent)
                                Button("退回") { _ = try? store.move(id: task.id, to: .inProgress) }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("进度")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("一句话说明当前进度", text: $progress)
                            .onSubmit { saveProgress(task) }
                        Button("保存进度") { saveProgress(task) }
                    }

                    sessionSection(task)

                    Text("更新于 \(task.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(18)
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .onAppear { sync(task) }
            .onChange(of: task.id) { _, _ in sync(task) }
        } else {
            ContentUnavailableView("选择一个任务", systemImage: "rectangle.3.group", description: Text("任务编号、进度和绑定的 agent 会话会显示在这里。"))
        }
    }

    @ViewBuilder
    private func sessionSection(_ task: BoardTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Agent 会话")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            if let session = task.session {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        AgentIconView(source: session.source, size: 18)
                        Text(session.title)
                            .font(.system(size: 13, weight: .medium))
                    }
                    Text("\(session.source.title) · \(session.id)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    if let status = session.status {
                        Text("会话状态 \(status)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if let url = session.url, let parsed = URL(string: url) {
                        Button("打开会话") {
                            NSWorkspace.shared.open(parsed)
                        }
                    }
                    Button("取消绑定") {
                        _ = try? store.update(id: task.id, patch: TaskPatch(clearSession: true))
                    }
                }
            }

            HStack(spacing: 8) {
                AgentIconView(source: source, size: 16)
                Picker("来源", selection: $source) {
                    ForEach(SessionSource.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .labelsHidden()
            }
            TextField("会话 ID", text: $sessionID)
            TextField("会话标题", text: $sessionTitle)
            TextField("会话链接", text: $sessionURL)
            Button(task.session == nil ? "绑定会话" : "更新绑定") {
                bind(task)
            }
            .disabled(sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func statusBinding(_ task: BoardTask) -> Binding<TaskStatus> {
        Binding(
            get: { task.status },
            set: { _ = try? store.move(id: task.id, to: $0) }
        )
    }

    private func sync(_ task: BoardTask) {
        progress = task.progress
        detail = task.detail
        sessionID = task.session?.id ?? ""
        sessionTitle = task.session?.title ?? ""
        sessionURL = task.session?.url ?? ""
        source = task.session?.source ?? .grokBuild
    }

    private func saveProgress(_ task: BoardTask) {
        _ = try? store.update(id: task.id, patch: TaskPatch(progress: progress))
    }

    private func saveDetail(_ task: BoardTask) {
        _ = try? store.update(id: task.id, patch: TaskPatch(detail: detail))
    }

    private func bind(_ task: BoardTask) {
        let id = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = sessionURL.isEmpty && source == .grokBuild && id.hasPrefix("bc-")
            ? "https://cursor.com/agents/\(id)"
            : (sessionURL.isEmpty ? nil : sessionURL)
        let session = AgentSession(
            id: id,
            title: sessionTitle.isEmpty ? id : sessionTitle,
            source: source,
            url: url,
            status: "linked",
            lastActivityAt: Date()
        )
        _ = try? store.update(id: task.id, patch: TaskPatch(session: session))
    }
}
