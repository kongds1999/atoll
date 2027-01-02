import AppKit
import SwiftUI

struct TaskDetailPanel: View {
    @Bindable var store: BoardStore

    var body: some View {
        TaskDetailView(store: store)
            .frame(width: 336)
            .frame(maxHeight: .infinity)
            .background(DetailSurface())
            .clipShape(RoundedRectangle(cornerRadius: AtollTheme.islandRadius, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
            .padding(.trailing, 10)
            .padding(.vertical, 10)
    }
}

struct TaskDetailView: View {
    @Bindable var store: BoardStore
    @State private var progress = ""
    @State private var labels = ""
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
                            .background(AtollTheme.color(for: task.status).opacity(0.18), in: Capsule())
                            .foregroundStyle(AtollTheme.color(for: task.status))
                        Button {
                            store.selectedTaskID = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                                .background(Color.primary.opacity(0.06), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("关闭详情")
                    }

                    Text(task.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.primary)

                    if !task.progress.isEmpty {
                        Text(task.progress)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("备注")
                        TextEditor(text: $detail)
                            .font(.system(size: 13))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 96)
                            .padding(8)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button("保存备注") { saveDetail(task) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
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
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("进度")
                        detailField("一句话说明当前进度", text: $progress)
                            .onSubmit { saveProgress(task) }
                        Button("保存进度") { saveProgress(task) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("标签")
                        detailField("多个短标签用逗号分隔", text: $labels)
                            .onSubmit { saveLabels(task) }
                        Button("保存标签") { saveLabels(task) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }

                    sessionSection(task)

                    Text("更新于 \(task.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(18)
            }
            .scrollIndicators(.automatic)
            .atollOverlayScrollers()
            .background(DetailEscapeMonitor(store: store))
            .onAppear { sync(task) }
            .onChange(of: task.id) { _, _ in sync(task) }
            .onChange(of: task.session) { previous, current in
                // Follow agent bindings without discarding an in-progress manual edit.
                guard sessionID == (previous?.id ?? ""),
                      sessionTitle == (previous?.title ?? ""),
                      sessionURL == (previous?.url ?? ""),
                      source == (previous?.source ?? .grokBuild) else { return }
                syncSession(current)
            }
            .onChange(of: task.detail) { oldValue, newValue in
                if detail == oldValue {
                    detail = newValue
                }
            }
            .onChange(of: task.labels) { old, new in
                if labels == old.joined(separator: ", ") { labels = new.joined(separator: ", ") }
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
                            .foregroundStyle(.primary)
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
                HStack(spacing: 8) {
                    if let url = session.url, let parsed = URL(string: url) {
                        Button("打开会话") {
                            NSWorkspace.shared.open(parsed)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button("取消绑定") {
                        _ = try? store.update(id: task.id, patch: TaskPatch(clearSession: true))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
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
            detailField("会话 ID", text: $sessionID)
            detailField("会话标题", text: $sessionTitle)
            detailField("会话链接", text: $sessionURL)
            Button(task.session == nil ? "绑定会话" : "更新绑定") {
                bind(task)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
    }

    private func detailField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func statusBinding(_ task: BoardTask) -> Binding<TaskStatus> {
        Binding(
            get: { task.status },
            set: { _ = try? store.move(id: task.id, to: $0) }
        )
    }

    private func sync(_ task: BoardTask) {
        progress = task.progress
        labels = task.labels.joined(separator: ", ")
        detail = task.detail
        syncSession(task.session)
    }

    private func syncSession(_ session: AgentSession?) {
        sessionID = session?.id ?? ""
        sessionTitle = session?.title ?? ""
        sessionURL = session?.url ?? ""
        source = session?.source ?? .grokBuild
    }

    private func saveLabels(_ task: BoardTask) {
        if let updated = try? store.update(id: task.id, patch: TaskPatch(labels: [labels])) {
            labels = updated.labels.joined(separator: ", ")
        }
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

// A focused search field can consume Escape before a SwiftUI cancel shortcut.
private struct DetailEscapeMonitor: NSViewRepresentable {
    let store: BoardStore

    final class Coordinator {
        var monitor: Any?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view, weak store] event in
            guard event.keyCode == 53,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                  let window = view?.window, window === event.window, window.isKeyWindow,
                  window.attachedSheet == nil, window.sheetParent == nil,
                  let store, store.selectedTaskID != nil else { return event }
            store.selectedTaskID = nil
            return nil
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }
}
