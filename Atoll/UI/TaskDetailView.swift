import AppKit
import SwiftUI

struct TaskDetailPanel: View {
    @Bindable var store: BoardStore

    var body: some View {
        TaskDetailView(store: store)
            .frame(width: 336)
            .frame(maxHeight: .infinity)
            .background(OverlaySurface())
            .clipShape(RoundedRectangle(cornerRadius: AtollTheme.islandRadius, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
            .padding(.trailing, 10)
            .padding(.vertical, 10)
            .environment(\.colorScheme, .dark)
    }
}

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
                    HStack(spacing: 8) {
                        NumberBadge(text: task.displayNumber)
                        Spacer()
                        Text(task.status.title)
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AtollTheme.color(for: task.status).opacity(0.22), in: Capsule())
                            .foregroundStyle(AtollTheme.color(for: task.status))
                        Button {
                            store.selectedTaskID = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("关闭详情")
                    }

                    Text(task.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)

                    if !task.progress.isEmpty {
                        Text(task.progress)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.82))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("备注")
                        TextEditor(text: $detail)
                            .font(.system(size: 13))
                            .foregroundStyle(.white)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 96)
                            .padding(8)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        OverlayCapsuleButton(title: "保存备注") { saveDetail(task) }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("状态")
                        Picker("状态", selection: statusBinding(task)) {
                            ForEach(TaskStatus.boardOrder) { status in
                                Text(status.title).tag(status)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .tint(.white)
                        if task.status == .forReview {
                            HStack(spacing: 8) {
                                OverlayCapsuleButton(title: "批准", prominent: true) {
                                    _ = try? store.move(id: task.id, to: .done)
                                }
                                OverlayCapsuleButton(title: "退回") {
                                    _ = try? store.move(id: task.id, to: .inProgress)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("进度")
                        overlayField("一句话说明当前进度", text: $progress)
                            .onSubmit { saveProgress(task) }
                        OverlayCapsuleButton(title: "保存进度") { saveProgress(task) }
                    }

                    sessionSection(task)

                    Text("更新于 \(task.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .padding(18)
            }
            .scrollIndicators(.automatic)
            .atollOverlayScrollers()
            .onAppear { sync(task) }
            .onChange(of: task.id) { _, _ in sync(task) }
            .onChange(of: task.detail) { oldValue, newValue in
                if detail == oldValue {
                    detail = newValue
                }
            }
            .onChange(of: task.progress) { oldValue, newValue in
                if progress == oldValue {
                    progress = newValue
                }
            }
        }
    }

    @ViewBuilder
    private func sessionSection(_ task: BoardTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Agent 会话")

            if let session = task.session {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        AgentIconView(source: session.source, size: 18)
                        Text(session.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    Text("\(session.source.title) · \(session.id)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                        .textSelection(.enabled)
                    if let status = session.status {
                        Text("会话状态 \(status)")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                HStack(spacing: 8) {
                    if let url = session.url, let parsed = URL(string: url) {
                        OverlayCapsuleButton(title: "打开会话") {
                            NSWorkspace.shared.open(parsed)
                        }
                    }
                    OverlayCapsuleButton(title: "取消绑定") {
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
                .tint(.white)
            }
            overlayField("会话 ID", text: $sessionID)
            overlayField("会话标题", text: $sessionTitle)
            overlayField("会话链接", text: $sessionURL)
            OverlayCapsuleButton(title: task.session == nil ? "绑定会话" : "更新绑定", prominent: true) {
                bind(task)
            }
            .disabled(sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
    }

    private func overlayField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
