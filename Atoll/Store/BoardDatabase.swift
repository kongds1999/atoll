import Foundation

final class BoardDatabase: @unchecked Sendable {
    static let schemaVersion = 3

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
                       created_at, updated_at, labels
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
                       created_at, updated_at, labels
                FROM tasks WHERE number = ? LIMIT 1;
                """)
            statement.bind(1, number)
            guard try statement.step() else { throw BoardError.notFound }
            return try readTask(statement)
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
                    updatedAt: now,
                    labels: BoardTask.normalizedLabels(draft.labels ?? [])
                )
                try insert(task)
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
                if let labels = patch.labels { task.labels = BoardTask.normalizedLabels(labels) }
                if let progress = patch.progress { task.progress = progress }
                if let status = patch.status { task.status = status }
                if patch.clearSession == true {
                    task.session = nil
                } else if let session = patch.session {
                    task.session = session
                } else if task.session == nil {
                    task.session = patch.sessionIfUnbound
                }
                task.updatedAt = Date()
                try persist(task)

                var event: StatusEvent?
                if previous != task.status {
                    event = StatusEvent.statusChange(for: task, from: previous)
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
                CREATE INDEX IF NOT EXISTS idx_tasks_status ON tasks(status);
                CREATE INDEX IF NOT EXISTS idx_tasks_session ON tasks(session_id);
                """)
            let version = try meta("schema_version").flatMap(Int.init) ?? 0
            if version < 1 {
                if try meta("next_number") == nil {
                    try setMeta("next_number", "1")
                }
            }
            if version < 2 {
                try db.execute("DROP TABLE IF EXISTS events;")
            }
            if version < 3 {
                try db.transaction {
                    try db.execute("ALTER TABLE tasks ADD COLUMN labels TEXT NOT NULL DEFAULT '[]';")
                    try setMeta("schema_version", String(Self.schemaVersion))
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
                created_at, updated_at, labels
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """)
        try bind(task, to: statement)
        try statement.step()
    }

    private func persist(_ task: BoardTask) throws {
        let statement = try db.prepare("""
            UPDATE tasks SET
                title = ?, detail = ?, progress = ?, status = ?,
                session_id = ?, session_title = ?, session_source = ?, session_url = ?, session_status = ?, session_activity = ?,
                updated_at = ?, labels = ?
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
        statement.bind(12, try encodedLabels(task))
        statement.bind(13, task.id.uuidString)
        try statement.step()
    }

    private func encodedLabels(_ task: BoardTask) throws -> String {
        String(decoding: try JSONEncoder().encode(task.labels), as: UTF8.self)
    }

    private func bind(_ task: BoardTask, to statement: SQLiteStatement) throws {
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
        statement.bind(15, try encodedLabels(task))
    }

    private func fetchTask(id: UUID) throws -> BoardTask {
        let statement = try db.prepare("""
            SELECT id, number, title, detail, progress, status,
                   session_id, session_title, session_source, session_url, session_status, session_activity,
                   created_at, updated_at, labels
            FROM tasks WHERE id = ? LIMIT 1;
            """)
        statement.bind(1, id.uuidString)
        guard try statement.step() else { throw BoardError.notFound }
        return try readTask(statement)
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
            let source = SessionSource.parse(statement.string(8))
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
            updatedAt: statement.date(13) ?? Date(),
            labels: try JSONDecoder().decode([String].self, from: Data((statement.string(14) ?? "[]").utf8))
        )
    }
}
