import Foundation

/// Agents can drop JSON files into Application Support/Atoll/inbox.
/// Each file is either a TaskDraft or a patch envelope.
final class InboxWatcher: @unchecked Sendable {
    private let store: BoardStore
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: CInt = -1
    private let queue = DispatchQueue(label: "app.atoll.board.inbox")

    init(store: BoardStore) {
        self.store = store
    }

    func start() {
        guard let directory = try? AppPaths.inboxDirectory else { return }
        descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .extend, .attrib], queue: queue)
        source.setEventHandler { [weak self] in
            self?.drain()
        }
        source.setCancelHandler { [weak self] in
            if let descriptor = self?.descriptor, descriptor >= 0 {
                close(descriptor)
            }
        }
        source.resume()
        self.source = source
        drain()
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
        defer { try? FileManager.default.removeItem(at: file) }
        guard let data = try? Data(contentsOf: file) else { return }
        Task { @MainActor in
            do {
                if let envelope = try? JSONDecoder.atoll.decode(InboxEnvelope.self, from: data) {
                    try apply(envelope)
                } else {
                    let draft = try JSONDecoder.atoll.decode(TaskDraft.self, from: data)
                    _ = try store.create(draft)
                }
            } catch {
                NSLog("Atoll inbox ignored \(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    @MainActor
    private func apply(_ envelope: InboxEnvelope) throws {
        if let number = envelope.number {
            let task = try store.task(number: number)
            _ = try store.update(id: task.id, patch: envelope.patch ?? TaskPatch())
        } else if let draft = envelope.draft {
            _ = try store.create(draft)
        }
    }
}

private struct InboxEnvelope: Decodable {
    var number: Int?
    var draft: TaskDraft?
    var patch: TaskPatch?
}
