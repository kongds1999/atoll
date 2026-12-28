import Foundation

final class BoardDatabase: @unchecked Sendable {
    static let schemaVersion = 1

    private let db: SQLiteDatabase
    private let queue = DispatchQueue(label: "app.atoll.board.db")

    init(path: String) throws {
        db = try SQLiteDatabase(path: path)
        try migrate()
    }

    static func defaultDirectory() throws -> URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = root.appendingPathComponent("Atoll", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("inbox", isDirectory: true), withIntermediateDirectories: true)
        return directory
    }

    static func openDefault() throws -> BoardDatabase {
        let directory = try defaultDirectory()
        return try BoardDatabase(path: directory.appendingPathComponent("board.sqlite").path)
    }

    func allTasks() throws -> [BoardTask] {
        try queue.sync {
            let statement = try db.prepare("""
                SELECT id, number, title, detail, progress, status,
                       session_id, session_title, session_source, session_url, session_status, session_activity,
                       created_at, updated_at
                FROM tasks
                ORDER BY number ASC;
                """)
            var tasks: [BoardTask] = []
            while try statement.step() {
                tasks.append(try readTask(statement))
            }
            return tasks
        }
    }

    func task(id: UUID) throws -> BoardTask {
        try queue.sync { try fetchTask(id: id) }
    }

    func task(number: Int) throws -> BoardTask {
        try queue.sync {
            let statement = try db.prepare("""
                SELECT id, number, title, detail, progress, status,
                       session_id, session_title, session_source, session_url, session_status, session_activity,
                       created_at, updated_at
                FROM tasks WHERE number = ? LIMIT 1;
                """)
            statement.bind(1, number)
            guard try statement.step() else { throw BoardError.notFound }
            return try readTask(statement)
        }
    }

    func recentEvents(limit: Int = 40) throws -> [StatusEvent] {
        try queue.sync {
            let statement = try db.prepare("""
                SELECT e.id, e.task_id, t.number, e.kind, e.from_status, e.to_status, e.message, e.created_at
                FROM events e
                JOIN tasks t ON t.id = e.task_id
                ORDER BY e.id DESC
                LIMIT ?;
                """)
            statement.bind(1, limit)
            var events: [StatusEvent] = []
            while try statement.step() {
                events.append(readEvent(statement))
            }
            return events
        }
    }

    @discardableResult
    func create(_ draft: TaskDraft) throws -> BoardTask {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw BoardError.invalidTitle }
        return try queue.sync {
            try db.transaction {
                let number = try nextNumber()
                let now = Date()
                let task = BoardTask(
                    id: UUID(),
                    number: number,
                    title: title,
                    detail: draft.detail ?? "",
                    progress: draft.progress ?? "",
                    status: draft.status ?? .queued,
                    session: draft.session,
                    createdAt: now,
                    updatedAt: now
                )
                try insert(task)
                try insertEvent(
                    taskID: task.id,
                    kind: "created",
                    from: nil,
                    to: task.status,
                    message: "\(task.displayNumber) 已创建"
                )
                return task
            }
        }
    }

    @discardableResult
    func update(id: UUID, patch: TaskPatch) throws -> (BoardTask, StatusEvent?) {
        try queue.sync {
            try db.transaction {
                var task = try fetchTask(id: id)
                let previous = task.status
                if let title = patch.title {
                    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { throw BoardError.invalidTitle }
                    task.title = trimmed
                }
                if let detail = patch.detail { task.detail = detail }
                if let progress = patch.progress { task.progress = progress }
                if let status = patch.status { task.status = status }
                if patch.clearSession == true {
                    task.session = nil
                } else if let session = patch.session {
                    task.session = session
                }
                task.updatedAt = Date()
                try persist(task)

                var event: StatusEvent?
                if previous != task.status {
                    let message = "\(task.displayNumber) \(previous.title) → \(task.status.title)"
                    try insertEvent(taskID: task.id, kind: "status", from: previous, to: task.status, message: message)
                    event = try latestEvent(for: task.id)
                } else if patch.session != nil || patch.clearSession == true {
                    try insertEvent(taskID: task.id, kind: "session", from: task.status, to: task.status, message: "\(task.displayNumber) 已更新会话绑定")
                    event = try latestEvent(for: task.id)
                }
                return (task, event)
            }
        }
    }

    func close() {
        queue.sync { db.close() }
    }

    func delete(id: UUID) throws {
        try queue.sync {
            try db.transaction {
                let task = try fetchTask(id: id)
                let events = try db.prepare("DELETE FROM events WHERE task_id = ?;")
                events.bind(1, task.id.uuidString)
                try events.step()
                let statement = try db.prepare("DELETE FROM tasks WHERE id = ?;")
                statement.bind(1, task.id.uuidString)
                try statement.step()
            }
        }
    }

    private func migrate() throws {
        try queue.sync {
            try db.execute("""
                CREATE TABLE IF NOT EXISTS meta (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS tasks (
                    id TEXT PRIMARY KEY,
                    number INTEGER NOT NULL UNIQUE,
                    title TEXT NOT NULL,
                    detail TEXT NOT NULL DEFAULT '',
                    progress TEXT NOT NULL DEFAULT '',
                    status TEXT NOT NULL,
                    session_id TEXT,
                    session_title TEXT,
                    session_source TEXT,
                    session_url TEXT,
                    session_status TEXT,
                    session_activity REAL,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );
                CREATE TABLE IF NOT EXISTS events (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    task_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    from_status TEXT,
                    to_status TEXT,
                    message TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    FOREIGN KEY(task_id) REFERENCES tasks(id) ON DELETE CASCADE
                );
                CREATE INDEX IF NOT EXISTS idx_tasks_status ON tasks(status);
                CREATE INDEX IF NOT EXISTS idx_tasks_session ON tasks(session_id);
                CREATE INDEX IF NOT EXISTS idx_events_task ON events(task_id);
                """)
            let version = try meta("schema_version").flatMap(Int.init) ?? 0
            if version < 1 {
                try setMeta("schema_version", String(Self.schemaVersion))
                if try meta("next_number") == nil {
                    try setMeta("next_number", "1")
                }
            }
        }
    }

    private func nextNumber() throws -> Int {
        let current = try meta("next_number").flatMap(Int.init) ?? 1
        try setMeta("next_number", String(current + 1))
        return current
    }

    private func meta(_ key: String) throws -> String? {
        let statement = try db.prepare("SELECT value FROM meta WHERE key = ? LIMIT 1;")
        statement.bind(1, key)
        guard try statement.step() else { return nil }
        return statement.string(0)
    }

    private func setMeta(_ key: String, _ value: String) throws {
        let statement = try db.prepare("INSERT INTO meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;")
        statement.bind(1, key)
        statement.bind(2, value)
        try statement.step()
    }

    private func insert(_ task: BoardTask) throws {
        let statement = try db.prepare("""
            INSERT INTO tasks (
                id, number, title, detail, progress, status,
                session_id, session_title, session_source, session_url, session_status, session_activity,
                created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """)
        bind(task, to: statement)
        try statement.step()
    }

    private func persist(_ task: BoardTask) throws {
        let statement = try db.prepare("""
            UPDATE tasks SET
                title = ?, detail = ?, progress = ?, status = ?,
                session_id = ?, session_title = ?, session_source = ?, session_url = ?, session_status = ?, session_activity = ?,
                updated_at = ?
            WHERE id = ?;
            """)
        statement.bind(1, task.title)
        statement.bind(2, task.detail)
        statement.bind(3, task.progress)
        statement.bind(4, task.status.rawValue)
        statement.bind(5, task.session?.id)
        statement.bind(6, task.session?.title)
        statement.bind(7, task.session?.source.rawValue)
        statement.bind(8, task.session?.url)
        statement.bind(9, task.session?.status)
        statement.bind(10, task.session?.lastActivityAt)
        statement.bind(11, task.updatedAt)
        statement.bind(12, task.id.uuidString)
        try statement.step()
    }

    private func bind(_ task: BoardTask, to statement: SQLiteStatement) {
        statement.bind(1, task.id.uuidString)
        statement.bind(2, task.number)
        statement.bind(3, task.title)
        statement.bind(4, task.detail)
        statement.bind(5, task.progress)
        statement.bind(6, task.status.rawValue)
        statement.bind(7, task.session?.id)
        statement.bind(8, task.session?.title)
        statement.bind(9, task.session?.source.rawValue)
        statement.bind(10, task.session?.url)
        statement.bind(11, task.session?.status)
        statement.bind(12, task.session?.lastActivityAt)
        statement.bind(13, task.createdAt)
        statement.bind(14, task.updatedAt)
    }

    private func fetchTask(id: UUID) throws -> BoardTask {
        let statement = try db.prepare("""
            SELECT id, number, title, detail, progress, status,
                   session_id, session_title, session_source, session_url, session_status, session_activity,
                   created_at, updated_at
            FROM tasks WHERE id = ? LIMIT 1;
            """)
        statement.bind(1, id.uuidString)
        guard try statement.step() else { throw BoardError.notFound }
        return try readTask(statement)
    }

    private func insertEvent(taskID: UUID, kind: String, from: TaskStatus?, to: TaskStatus?, message: String) throws {
        let statement = try db.prepare("""
            INSERT INTO events (task_id, kind, from_status, to_status, message, created_at)
            VALUES (?, ?, ?, ?, ?, ?);
            """)
        statement.bind(1, taskID.uuidString)
        statement.bind(2, kind)
        statement.bind(3, from?.rawValue)
        statement.bind(4, to?.rawValue)
        statement.bind(5, message)
        statement.bind(6, Date())
        try statement.step()
    }

    private func latestEvent(for taskID: UUID) throws -> StatusEvent? {
        let statement = try db.prepare("""
            SELECT e.id, e.task_id, t.number, e.kind, e.from_status, e.to_status, e.message, e.created_at
            FROM events e
            JOIN tasks t ON t.id = e.task_id
            WHERE e.task_id = ?
            ORDER BY e.id DESC
            LIMIT 1;
            """)
        statement.bind(1, taskID.uuidString)
        guard try statement.step() else { return nil }
        return readEvent(statement)
    }

    private func readTask(_ statement: SQLiteStatement) throws -> BoardTask {
        guard let idText = statement.string(0), let id = UUID(uuidString: idText) else {
            throw BoardError.database("任务 ID 损坏")
        }
        guard let statusText = statement.string(5), let status = TaskStatus(rawValue: statusText) else {
            throw BoardError.invalidStatus(statement.string(5) ?? "")
        }
        var session: AgentSession?
        if let sessionID = statement.string(6), !sessionID.isEmpty {
            let source = SessionSource(rawValue: statement.string(8) ?? "") ?? .custom
            session = AgentSession(
                id: sessionID,
                title: statement.string(7) ?? sessionID,
                source: source,
                url: statement.string(9),
                status: statement.string(10),
                lastActivityAt: statement.date(11)
            )
        }
        return BoardTask(
            id: id,
            number: statement.int(1),
            title: statement.string(2) ?? "",
            detail: statement.string(3) ?? "",
            progress: statement.string(4) ?? "",
            status: status,
            session: session,
            createdAt: statement.date(12) ?? Date(),
            updatedAt: statement.date(13) ?? Date()
        )
    }

    private func readEvent(_ statement: SQLiteStatement) -> StatusEvent {
        StatusEvent(
            id: statement.int64(0),
            taskID: UUID(uuidString: statement.string(1) ?? "") ?? UUID(),
            taskNumber: statement.int(2),
            kind: statement.string(3) ?? "",
            fromStatus: statement.string(4).flatMap(TaskStatus.init(rawValue:)),
            toStatus: statement.string(5).flatMap(TaskStatus.init(rawValue:)),
            message: statement.string(6) ?? "",
            createdAt: statement.date(7) ?? Date()
        )
    }
}
