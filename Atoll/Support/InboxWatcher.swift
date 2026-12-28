import Foundation

/// Agents can drop JSON files into Application Support/Atoll/inbox.
/// Each file is either a TaskDraft or a patch envelope.
final class InboxWatcher: @unchecked Sendable {
    private let store: BoardStore
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: CInt = -1
    private let queue = DispatchQueue(label: "app.atoll.board.inbox")
    private var processing: [URL: InboxFileStamp] = [:]
    private var firstSeen: [URL: Date] = [:]
    private var lastStamp: [URL: InboxFileStamp] = [:]
    private var drainScheduled = false
    private let settleTimeout: TimeInterval = 8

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
            self?.scheduleDrain(after: 0.2)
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

    private func scheduleDrain(after delay: TimeInterval) {
        guard !drainScheduled else { return }
        drainScheduled = true
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.drainScheduled = false
            self.drain()
        }
    }

    private func drain() {
        guard let directory = try? AppPaths.inboxDirectory else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let present = Set(files)
        firstSeen = firstSeen.filter { present.contains($0.key) }
        lastStamp = lastStamp.filter { present.contains($0.key) }
        // Apply inbox files in write order, and finish one file before the
        // next, so a late retry cannot overwrite a newer patch.
        let jsonFiles = files
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { lhs, rhs in
                let left = InboxFileStamp.read(lhs)?.modified ?? 0
                let right = InboxFileStamp.read(rhs)?.modified ?? 0
                if left != right { return left < right }
                return lhs.lastPathComponent < rhs.lastPathComponent
            }
        if !processing.isEmpty {
            scheduleDrain(after: 0.2)
            return
        }
        for file in jsonFiles {
            switch process(file) {
            case .retry, .skipped:
                scheduleDrain(after: 0.2)
                return
            case .done:
                if !processing.isEmpty { return }
            }
        }
    }

    private enum ProcessResult {
        case done
        case retry
        case skipped
    }

    private func process(_ file: URL) -> ProcessResult {
        guard processing[file] == nil else { return .skipped }
        guard isSettled(file), let stamp = InboxFileStamp.read(file), let data = try? Data(contentsOf: file), !data.isEmpty else {
            return waitOrArchive(file)
        }
        firstSeen.removeValue(forKey: file)
        lastStamp.removeValue(forKey: file)
        processing[file] = stamp
        Task { @MainActor in
            do {
                switch try InboxParser.payload(from: data) {
                case .create(let draft):
                    _ = try store.create(draft)
                case .update(let number, let patch):
                    let task = try store.task(number: number)
                    _ = try store.update(id: task.id, patch: patch)
                }
                self.queue.async {
                    self.finish(file, stamp: stamp, applied: true)
                }
            } catch {
                self.queue.async {
                    let current = InboxFileStamp.read(file)
                    if current != stamp || self.isRecentlyModified(file, within: self.settleTimeout) {
                        self.processing.removeValue(forKey: file)
                        self.noteChange(file)
                        self.scheduleDrain(after: 0.25)
                        return
                    }
                    NSLog("Atoll inbox ignored \(file.lastPathComponent): \(error.localizedDescription)")
                    self.finish(file, stamp: stamp, applied: false)
                }
            }
        }
        return .done
    }

    private func waitOrArchive(_ file: URL) -> ProcessResult {
        noteChange(file)
        let seen = firstSeen[file] ?? Date()
        firstSeen[file] = seen
        if Date().timeIntervalSince(seen) >= settleTimeout {
            NSLog("Atoll inbox ignored abandoned file \(file.lastPathComponent)")
            archiveFailed(file)
            firstSeen.removeValue(forKey: file)
            lastStamp.removeValue(forKey: file)
            return .done
        }
        return .retry
    }

    private func noteChange(_ file: URL) {
        guard let stamp = InboxFileStamp.read(file) else { return }
        if lastStamp[file] != stamp {
            lastStamp[file] = stamp
            firstSeen[file] = Date()
        } else if firstSeen[file] == nil {
            firstSeen[file] = Date()
        }
    }

    private func finish(_ file: URL, stamp: InboxFileStamp, applied: Bool) {
        processing.removeValue(forKey: file)
        // A later drop can reuse the same name. Only remove or archive the
        // file this pass actually read.
        if InboxFileStamp.read(file) == stamp {
            if applied {
                try? FileManager.default.removeItem(at: file)
            } else {
                archiveFailed(file)
            }
        }
        drain()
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

struct InboxFileStamp: Equatable {
    var inode: UInt64
    var size: Int
    var modified: TimeInterval

    static func read(_ file: URL) -> InboxFileStamp? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path) else { return nil }
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        let modified = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return InboxFileStamp(inode: inode, size: size, modified: modified)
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
