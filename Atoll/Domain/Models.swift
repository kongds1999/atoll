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

enum SessionSource: String, Codable, CaseIterable, Sendable {
    case grokBuild = "grok-build"
    case cursor
    case claude
    case custom

    var title: String {
        switch self {
        case .grokBuild: "Grok Build"
        case .cursor: "Cursor"
        case .claude: "Claude"
        case .custom: "自定义"
        }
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

    var displayNumber: String {
        String(format: "#%03d", number)
    }
}

struct StatusEvent: Codable, Hashable, Sendable, Identifiable {
    var id: Int64
    var taskID: UUID
    var taskNumber: Int
    var kind: String
    var fromStatus: TaskStatus?
    var toStatus: TaskStatus?
    var message: String
    var createdAt: Date
}

struct TaskDraft: Codable, Sendable {
    var title: String
    var detail: String?
    var progress: String?
    var status: TaskStatus?
    var session: AgentSession?
}

struct TaskPatch: Codable, Sendable {
    var title: String?
    var detail: String?
    var progress: String?
    var status: TaskStatus?
    var session: AgentSession?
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
