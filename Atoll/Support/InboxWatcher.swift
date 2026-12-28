import Foundation

/// Agents can drop JSON files into Application Support/Atoll/inbox.
/// Each file is either a TaskDraft or a patch envelope.
final class InboxWatcher: @unchecked Sendable {
    private let store: BoardStore
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: CInt = -1
    private let queue = DispatchQueue(label: "app.atoll.board.inbox")
    private var processing: Set<URL> = []

    init(store: BoardStore) {
        self.store = store
    }

    func start() {
        guard let directory = try? AppPaths.inboxDirectory else { return }
        descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .extend, .attrib], queue: queue)
        source.setEventHandler { [weak self] in
            // Writers often create the file before the JSON is complete.
            self?.queue.asyncAfter(deadline: .now() + 0.2) {
                self?.drain()
            }
        }
        source.setCancelHandler { [weak self] in
            if let descriptor = self?.descriptor, descriptor >= 0 {
                close(descriptor)
            }
        }
        source.resume()
        self.source = source
        queue.async { [weak self] in
            self?.drain()
        }
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func drain() {
        guard let directory = try? AppPaths.inboxDirectory else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension.lowercased() == "json" {
            process(file)
        }
    }

    private func process(_ file: URL) {
        guard !processing.contains(file) else { return }
        guard isSettled(file) else {
            queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.drain()
            }
            return
        }
        guard let data = try? Data(contentsOf: file), !data.isEmpty else { return }
        processing.insert(file)
        Task { @MainActor in
            do {
                switch try InboxParser.payload(from: data) {
                case .create(let draft):
                    _ = try store.create(draft)
                case .update(let number, let patch):
                    let task = try store.task(number: number)
                    _ = try store.update(id: task.id, patch: patch)
                }
                try? FileManager.default.removeItem(at: file)
            } catch {
                if self.isRecentlyModified(file, within: 2) {
                    self.queue.async {
                        self.processing.remove(file)
                    }
                    self.queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                        self?.drain()
                    }
                    return
                }
                NSLog("Atoll inbox ignored \(file.lastPathComponent): \(error.localizedDescription)")
                self.archiveFailed(file)
            }
            self.queue.async {
                self.processing.remove(file)
            }
        }
    }

    private func isSettled(_ file: URL) -> Bool {
        let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        guard let modified = values?.contentModificationDate, (values?.fileSize ?? 0) > 0 else { return false }
        return Date().timeIntervalSince(modified) >= 0.15
    }

    private func isRecentlyModified(_ file: URL, within seconds: TimeInterval) -> Bool {
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let modified else { return false }
        return Date().timeIntervalSince(modified) < seconds
    }

    private func archiveFailed(_ file: URL) {
        let failed = file.deletingLastPathComponent().appendingPathComponent("failed", isDirectory: true)
        try? FileManager.default.createDirectory(at: failed, withIntermediateDirectories: true)
        let destination = failed.appendingPathComponent(file.lastPathComponent)
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.moveItem(at: file, to: destination)
    }
}

enum InboxPayload {
    case create(TaskDraft)
    case update(number: Int, patch: TaskPatch)
}

enum InboxParser {
    static func payload(from data: Data) throws -> InboxPayload {
        // A bare task draft also decodes as an empty envelope, because every
        // envelope field is optional. Only treat it as an envelope when it
        // actually names a task to create or update.
        if let envelope = try? JSONDecoder.atoll.decode(InboxEnvelope.self, from: data) {
            if let number = envelope.number {
                return .update(number: number, patch: envelope.patch ?? TaskPatch())
            }
            if let draft = envelope.draft {
                return .create(draft)
            }
        }
        return .create(try JSONDecoder.atoll.decode(TaskDraft.self, from: data))
    }
}

private struct InboxEnvelope: Decodable {
    var number: Int?
    var draft: TaskDraft?
    var patch: TaskPatch?
}
