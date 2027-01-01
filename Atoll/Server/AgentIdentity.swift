import Foundation

/// Only the calling process can supply its environment. The shared app never reads its own.
struct AgentIdentity: Equatable {
    let id: String
    let source: SessionSource

    static func from(environment: [String: String], client: SessionSource? = nil) -> Self? {
        let keys: [(SessionSource, String)] = [
            (.codex, "CODEX_THREAD_ID"), (.codex, "CODEX_SESSION_ID"),
            (.cursor, "CURSOR_CONVERSATION_ID"), (.claude, "CLAUDE_CODE_SESSION_ID"),
            (.gemini, "GEMINI_SESSION_ID")
        ]
        for (source, key) in keys where client == nil || client == source {
            if let id = nonempty(environment[key]) {
                return Self(id: id, source: source)
            }
        }
        return nil
    }

    static func from(metadata: [String: Any], client: SessionSource? = nil) -> Self? {
        let info = metadata["io.modelcontextprotocol/clientInfo"] as? [String: Any]
        let source = nonempty(metadata["session_source"]) ?? nonempty(info?["name"])
        for key in ["session_id", "sessionId", "threadId", "conversationId"] {
            if let id = nonempty(metadata[key]) {
                return Self(id: id, source: source.map(SessionSource.parse) ?? client ?? .custom)
            }
        }
        return nil
    }

    static func nonempty(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// One instance per stdio stream. HTTP requests never share initialization state.
struct MCPClientContext {
    let environment: [String: String]
    private var client: SessionSource?
    private var initialIdentity: AgentIdentity?

    init(environment: [String: String]) {
        self.environment = environment
    }

    mutating func prepare(_ request: [String: Any]) -> [String: Any]? {
        guard var params = request["params"] as? [String: Any] else { return nil }
        var metadata = params["_meta"] as? [String: Any] ?? [:]
        if request["method"] as? String == "initialize" {
            let info = params["clientInfo"] as? [String: Any] ?? [:]
            client = (info["name"] as? String).map(SessionSource.parse)
            initialIdentity = AgentIdentity.from(metadata: metadata, client: client)
                ?? AgentIdentity.from(metadata: info, client: client)
            return nil
        }
        guard request["method"] as? String == "tools/call",
              let name = params["name"] as? String,
              ["create_task", "update_task", "move_task"].contains(name),
              let identity = AgentIdentity.from(metadata: metadata, client: client)
                ?? initialIdentity ?? AgentIdentity.from(environment: environment, client: client)
        else { return nil }

        metadata["session_id"] = identity.id
        metadata["session_source"] = identity.source.rawValue
        params["_meta"] = metadata
        var result = request
        result["params"] = params
        return result
    }
}
