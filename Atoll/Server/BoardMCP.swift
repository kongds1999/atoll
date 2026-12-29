import Foundation

enum BoardMCP {
    static let protocolVersion = "2025-03-26"
    static let supportedVersions = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]

    @MainActor
    static func handle(_ body: Data, store: BoardStore) -> (status: Int, data: Data?) {
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return (200, encode(rpcError(id: nil, code: -32700, message: "Parse error")))
        }
        let id = object["id"]
        let method = object["method"] as? String ?? ""
        let params = object["params"] as? [String: Any] ?? [:]

        if id == nil || id is NSNull {
            return (202, nil)
        }

        do {
            let result = try dispatch(method: method, params: params, store: store)
            return (200, encode(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result]))
        } catch let failure as MCPFailure {
            return (200, encode(rpcError(id: id, code: failure.code, message: failure.message)))
        } catch {
            return (200, encode(rpcError(id: id, code: -32000, message: error.localizedDescription)))
        }
    }

    @MainActor
    private static func dispatch(method: String, params: [String: Any], store: BoardStore) throws -> Any {
        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? protocolVersion
            let version = supportedVersions.contains(requested) ? requested : protocolVersion
            return [
                "protocolVersion": version,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "atoll", "version": "1.0.0"],
                "instructions": "Atoll 是本机任务看板。先打开 Atoll 应用，再用这些工具创建任务、绑定会话并更新状态。"
            ]
        case "ping":
            return [String: Any]()
        case "tools/list":
            return ["tools": tools]
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            guard tools.contains(where: { $0["name"] as? String == name }) else {
                throw MCPFailure(code: -32602, message: "未知工具 \(name)")
            }
            do {
                return try call(name: name, arguments: arguments, store: store)
            } catch {
                return errorResult(error)
            }
        default:
            throw MCPFailure(code: -32601, message: "Method not found: \(method)")
        }
    }

    @MainActor
    private static func call(name: String, arguments: [String: Any], store: BoardStore) throws -> [String: Any] {
        switch name {
        case "list_tasks":
            let status = try optionalStatus(arguments["status"])
            let tasks = store.tasks.filter { status == nil || $0.status == status }
            return textResult(tasks)
        case "get_task":
            let task = try store.task(number: try intValue(arguments["number"], name: "number"))
            return textResult(task)
        case "create_task":
            let draft = TaskDraft(
                title: try stringValue(arguments["title"], name: "title"),
                detail: arguments["detail"] as? String,
                progress: arguments["progress"] as? String,
                status: try optionalStatus(arguments["status"]) ?? .queued,
                session: try sessionValue(arguments)
            )
            return textResult(try store.create(draft))
        case "update_task":
            let task = try store.task(number: try intValue(arguments["number"], name: "number"))
            let patch = TaskPatch(
                title: arguments["title"] as? String,
                detail: arguments["detail"] as? String,
                progress: arguments["progress"] as? String,
                status: try optionalStatus(arguments["status"]),
                session: try sessionValue(arguments, existing: task.session),
                clearSession: arguments["clear_session"] as? Bool
            )
            return textResult(try store.update(id: task.id, patch: patch))
        case "move_task":
            let task = try store.task(number: try intValue(arguments["number"], name: "number"))
            guard let status = try optionalStatus(arguments["status"]) else {
                throw MCPFailure(code: -32602, message: "move_task 需要 status")
            }
            return textResult(try store.move(id: task.id, to: status))
        case "bind_session":
            let task = try store.task(number: try intValue(arguments["number"], name: "number"))
            guard let session = try sessionValue(arguments, existing: task.session, required: true) else {
                throw MCPFailure(code: -32602, message: "bind_session 需要 session_id")
            }
            return textResult(try store.update(id: task.id, patch: TaskPatch(session: session)))
        case "delete_task":
            let task = try store.task(number: try intValue(arguments["number"], name: "number"))
            try store.delete(id: task.id)
            return textResult(["ok": true, "number": task.number])
        default:
            throw MCPFailure(code: -32602, message: "未知工具 \(name)")
        }
    }

    private static var tools: [[String: Any]] {
        [
            tool("list_tasks", "列出看板上的任务。可按状态筛选。", [
                "status": statusProperty
            ]),
            tool("get_task", "按编号读取一个任务，包含会话绑定。", [
                "number": ["type": "integer", "description": "任务编号，例如 1 表示 #001"]
            ], required: ["number"]),
            tool("create_task", "创建任务。可同时绑定 agent 会话。", [
                "title": ["type": "string", "description": "任务标题"],
                "progress": ["type": "string", "description": "一句话进度"],
                "detail": ["type": "string", "description": "备注"],
                "status": statusProperty,
                "session_id": ["type": "string", "description": "会话 ID，例如 bc-…"],
                "session_title": ["type": "string"],
                "session_source": sourceProperty,
                "session_url": ["type": "string"],
                "session_status": ["type": "string"]
            ], required: ["title"]),
            tool("update_task", "更新任务的标题、进度、备注、状态或会话。省略或传 null 的会话字段会保留原值。", [
                "number": ["type": "integer"],
                "title": ["type": "string"],
                "progress": ["type": "string"],
                "detail": ["type": "string"],
                "status": statusProperty,
                "session_id": ["type": "string"],
                "session_title": ["type": "string"],
                "session_source": sourceProperty,
                "session_url": ["type": "string"],
                "session_status": ["type": "string"],
                "clear_session": ["type": "boolean", "description": "为 true 时取消会话绑定"]
            ], required: ["number"]),
            tool("move_task", "把任务移到另一个状态。", [
                "number": ["type": "integer"],
                "status": statusProperty
            ], required: ["number", "status"]),
            tool("bind_session", "把任务绑定到一个 agent 会话。", [
                "number": ["type": "integer"],
                "session_id": ["type": "string"],
                "session_title": ["type": "string"],
                "session_source": sourceProperty,
                "session_url": ["type": "string"],
                "session_status": ["type": "string"]
            ], required: ["number", "session_id"]),
            tool("delete_task", "删除一个任务。编号不会回收。", [
                "number": ["type": "integer"]
            ], required: ["number"])
        ]
    }

    private static var statusProperty: [String: Any] {
        [
            "type": "string",
            "enum": ["queued", "in_progress", "for_review", "done", "canceled"],
            "description": "queued、in_progress、for_review、done 或 canceled"
        ]
    }

    private static var sourceProperty: [String: Any] {
        [
            "type": "string",
            "description": "grok-build、cursor、claude、codex、gemini、copilot、windsurf 或 custom"
        ]
    }

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any], required: [String] = []) -> [String: Any] {
        var schema: [String: Any] = [
            "type": "object",
            "properties": properties
        ]
        if !required.isEmpty {
            schema["required"] = required
        }
        return [
            "name": name,
            "description": description,
            "inputSchema": schema
        ]
    }

    private static func textResult(_ value: Any) -> [String: Any] {
        let data = (try? JSONSerialization.data(withJSONObject: jsonReady(value), options: [.sortedKeys, .prettyPrinted])) ?? Data("{}".utf8)
        let text = String(data: data, encoding: .utf8) ?? "{}"
        return [
            "content": [["type": "text", "text": text]],
            "isError": false
        ]
    }

    private static func errorResult(_ error: Error) -> [String: Any] {
        let message: String
        if let failure = error as? MCPFailure {
            message = failure.message
        } else {
            message = error.localizedDescription
        }
        return [
            "content": [["type": "text", "text": message]],
            "isError": true
        ]
    }

    private static func jsonReady(_ value: Any) -> Any {
        if let task = value as? BoardTask {
            return (try? JSONSerialization.jsonObject(with: JSONEncoder.atoll.encode(task))) ?? [:]
        }
        if let tasks = value as? [BoardTask] {
            return (try? JSONSerialization.jsonObject(with: JSONEncoder.atoll.encode(tasks))) ?? []
        }
        return value
    }

    private static func optionalStatus(_ raw: Any?) throws -> TaskStatus? {
        guard let raw else { return nil }
        guard let text = raw as? String, let status = TaskStatus(rawValue: text) else {
            throw MCPFailure(code: -32602, message: "未知状态")
        }
        return status
    }

    private static let sessionKeys = ["session_id", "session_title", "session_source", "session_url", "session_status"]

    private static func sessionValue(_ arguments: [String: Any], existing: AgentSession? = nil, required: Bool = false) throws -> AgentSession? {
        let hasSessionFields = sessionKeys.contains { provided(arguments[$0]) != nil }
        guard hasSessionFields else {
            if required {
                throw MCPFailure(code: -32602, message: "缺少 session_id")
            }
            return nil
        }

        let providedID = (provided(arguments["session_id"]) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: String
        if let providedID, !providedID.isEmpty {
            id = providedID
        } else if let existing {
            id = existing.id
        } else {
            throw MCPFailure(code: -32602, message: "缺少 session_id")
        }

        let base = existing?.id == id ? existing : nil
        let source: SessionSource
        if let raw = provided(arguments["session_source"]) {
            source = SessionSource.parse(raw as? String)
        } else {
            source = base?.source ?? .custom
        }

        let title: String
        if let raw = provided(arguments["session_title"]) as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            title = trimmed.isEmpty ? id : raw
        } else {
            title = base?.title ?? id
        }

        let url: String?
        if let raw = provided(arguments["session_url"]) {
            let text = raw as? String
            url = (text?.isEmpty ?? true) ? nil : text
        } else if let base {
            url = base.url
        } else if source == .grokBuild, id.hasPrefix("bc-") {
            url = "https://cursor.com/agents/\(id)"
        } else {
            url = nil
        }

        let status: String?
        if let raw = provided(arguments["session_status"]) {
            status = raw as? String
        } else {
            status = base?.status
        }

        return AgentSession(
            id: id,
            title: title,
            source: source,
            url: url,
            status: status,
            lastActivityAt: Date()
        )
    }

    private static func provided(_ raw: Any?) -> Any? {
        guard let raw, !(raw is NSNull) else { return nil }
        return raw
    }

    private static func stringValue(_ raw: Any?, name: String) throws -> String {
        guard let text = raw as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MCPFailure(code: -32602, message: "缺少 \(name)")
        }
        return text
    }

    private static func intValue(_ raw: Any?, name: String) throws -> Int {
        if let number = raw as? Int { return number }
        if let number = raw as? NSNumber { return number.intValue }
        if let text = raw as? String, let number = Int(text.replacingOccurrences(of: "#", with: "")) { return number }
        throw MCPFailure(code: -32602, message: "缺少 \(name)")
    }

    private static func rpcError(id: Any?, code: Int, message: String) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": ["code": code, "message": message]
        ]
    }

    private static func encode(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }
}

private struct MCPFailure: Error {
    var code: Int
    var message: String
}
