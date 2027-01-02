import Foundation

enum TaskStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case queued
    case inProgress = "in_progress"
    case forReview = "for_review"
    case done
    case canceled

    var id: String { rawValue }

    var title: String {
        switch self {
        case .queued: "Queued"
        case .inProgress: "In Progress"
        case .forReview: "For Review"
        case .done: "Done"
        case .canceled: "Canceled"
        }
    }

    var subtitle: String {
        switch self {
        case .queued: "排队"
        case .inProgress: "进行中"
        case .forReview: "待审阅"
        case .done: "完成"
        case .canceled: "已取消"
        }
    }

    var isTerminal: Bool {
        self == .done || self == .canceled
    }

    static let boardOrder: [TaskStatus] = [.queued, .inProgress, .forReview, .done, .canceled]
}

enum SessionSource: String, Codable, CaseIterable, Sendable, Identifiable {
    case grokBuild = "grok-build"
    case cursor
    case claude
    case codex
    case gemini
    case copilot
    case windsurf
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grokBuild: "Grok Build"
        case .cursor: "Cursor"
        case .claude: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .copilot: "Copilot"
        case .windsurf: "Windsurf"
        case .custom: "自定义"
        }
    }

    static func parse(_ raw: String?) -> SessionSource {
        let key = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "-")
        if let exact = SessionSource(rawValue: key) {
            return exact
        }
        switch key {
        case "grok", "grokbuild", "grok-build-cli":
            return .grokBuild
        case "claude-code", "claudecode", "anthropic":
            return .claude
        case "openai", "openai-codex", "chatgpt", "codex-cli", "codex-cli-rs", "codex-mcp-client":
            return .codex
        case "gemini-cli", "google", "google-gemini":
            return .gemini
        case "github", "github-copilot", "copilot-cli":
            return .copilot
        case "codeium", "devin":
            return .windsurf
        default:
            return .custom
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SessionSource.parse(raw)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

struct AgentSession: Codable, Hashable, Sendable {
    var id: String
    var title: String
    var source: SessionSource
    var url: String?
    var status: String?
    var lastActivityAt: Date?

    var shortID: String {
        if id.count <= 12 { return id }
        return String(id.prefix(8)) + "…"
    }
}

struct BoardTask: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var number: Int
    var title: String
    var detail: String
    var progress: String
    var status: TaskStatus
    var session: AgentSession?
    var createdAt: Date
    var updatedAt: Date

    var labels: [String] = []

    var progressSummary: String {
        progress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? status.subtitle : progress
    }

    static func normalizedLabels(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ",，").union(.newlines)) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var displayNumber: String {
        String(format: "#%03d", number)
    }

    /// Popup copy keeps titles short enough for the island alert.
    static let announcementTitleLimit = 12

    var announcementTitle: String {
        Self.clippedAnnouncementTitle(title)
    }

    static func clippedAnnouncementTitle(_ title: String, limit: Int = announcementTitleLimit) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard limit > 0 else { return "" }
        guard trimmed.count > limit else { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: max(limit - 1, 0))
        return String(trimmed[..<end]) + "…"
    }
}

struct StatusEvent: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var taskID: UUID
    var taskNumber: Int
    var kind: String
    var fromStatus: TaskStatus?
    var toStatus: TaskStatus?
    var message: String
    var createdAt: Date

    var shouldAnnounce: Bool {
        kind == "created" || (kind == "status" && (toStatus == .done || toStatus == .forReview))
    }

    func announcementHeadline(for task: BoardTask?) -> String {
        guard let task else { return message }
        let title = task.announcementTitle
        guard !title.isEmpty else { return message }
        return "\(message) · \(title)"
    }

    static func created(for task: BoardTask) -> StatusEvent {
        StatusEvent(
            id: UUID(),
            taskID: task.id,
            taskNumber: task.number,
            kind: "created",
            fromStatus: nil,
            toStatus: task.status,
            message: "\(task.displayNumber) 已创建",
            createdAt: Date()
        )
    }

    static func statusChange(for task: BoardTask, from previous: TaskStatus) -> StatusEvent {
        StatusEvent(
            id: UUID(),
            taskID: task.id,
            taskNumber: task.number,
            kind: "status",
            fromStatus: previous,
            toStatus: task.status,
            message: {
                switch task.status {
                case .done: "\(task.displayNumber) 已完成"
                case .forReview: "\(task.displayNumber) 待审阅"
                default: "\(task.displayNumber) \(previous.title) → \(task.status.title)"
                }
            }(),
            createdAt: Date()
        )
    }
}

struct TaskDraft: Codable, Sendable {
    var title: String
    var detail: String?
    var progress: String?
    var labels: [String]?
    var status: TaskStatus?
    var session: AgentSession?
}

struct TaskPatch: Codable, Sendable {
    var title: String?
    var detail: String?
    var progress: String?
    var labels: [String]?
    var status: TaskStatus?
    var session: AgentSession?
    var sessionIfUnbound: AgentSession?
    var clearSession: Bool?
}

enum BoardError: Error, LocalizedError, Equatable, Sendable {
    case notFound
    case invalidTitle
    case invalidStatus(String)
    case database(String)
    case unauthorized
    case badRequest(String)

    var errorDescription: String? {
        switch self {
        case .notFound: "找不到这个任务"
        case .invalidTitle: "任务标题不能为空"
        case .invalidStatus(let value): "未知状态：\(value)"
        case .database(let message): message
        case .unauthorized: "本地接口需要令牌"
        case .badRequest(let message): message
        }
    }
}
