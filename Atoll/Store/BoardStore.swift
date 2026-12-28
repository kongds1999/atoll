import Foundation
import Observation

@MainActor
@Observable
final class BoardStore {
    private(set) var tasks: [BoardTask] = []
    private(set) var events: [StatusEvent] = []
    private(set) var lastError: String?
    var selectedTaskID: UUID?
    var highlightedEvent: StatusEvent?

    private let database: BoardDatabase
    private var listeners: [UUID: @Sendable (StatusEvent?) -> Void] = [:]

    init(database: BoardDatabase) {
        self.database = database
        reload()
    }

    var selectedTask: BoardTask? {
        guard let selectedTaskID else { return nil }
        return tasks.first { $0.id == selectedTaskID }
    }

    func tasks(in status: TaskStatus) -> [BoardTask] {
        tasks.filter { $0.status == status }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func count(in status: TaskStatus) -> Int {
        tasks.filter { $0.status == status }.count
    }

    var activeCount: Int {
        count(in: .inProgress) + count(in: .forReview)
    }

    func reload() {
        do {
            tasks = try database.allTasks()
            events = try database.recentEvents()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    @discardableResult
    func create(_ draft: TaskDraft) throws -> BoardTask {
        let task = try database.create(draft)
        reload()
        notify(nil)
        return task
    }

    @discardableResult
    func update(id: UUID, patch: TaskPatch) throws -> BoardTask {
        let (task, event) = try database.update(id: id, patch: patch)
        reload()
        if let event, event.kind == "status" {
            highlightedEvent = event
        }
        notify(event)
        return task
    }

    @discardableResult
    func move(id: UUID, to status: TaskStatus) throws -> BoardTask {
        try update(id: id, patch: TaskPatch(status: status))
    }

    @discardableResult
    func move(number: Int, to status: TaskStatus) throws -> BoardTask {
        let task = try database.task(number: number)
        return try move(id: task.id, to: status)
    }

    func delete(id: UUID) throws {
        try database.delete(id: id)
        if selectedTaskID == id { selectedTaskID = nil }
        reload()
        notify(nil)
    }

    func task(number: Int) throws -> BoardTask {
        try database.task(number: number)
    }

    func addListener(_ listener: @escaping @Sendable (StatusEvent?) -> Void) -> UUID {
        let id = UUID()
        listeners[id] = listener
        return id
    }

    func removeListener(_ id: UUID) {
        listeners[id] = nil
    }

    private func notify(_ event: StatusEvent?) {
        for listener in listeners.values {
            listener(event)
        }
    }
}
