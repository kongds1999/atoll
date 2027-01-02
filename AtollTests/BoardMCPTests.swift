import XCTest
@testable import Atoll

@MainActor
final class BoardMCPTests: XCTestCase {
    private var database: BoardDatabase!
    private var store: BoardStore!
    private var path: String!

    override func setUp() async throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("atoll-mcp-\(UUID().uuidString).sqlite").path
        database = try BoardDatabase(path: path)
        store = BoardStore(database: database)
    }

    override func tearDown() async throws {
        database.close()
        try? FileManager.default.removeItem(atPath: path)
        try? FileManager.default.removeItem(atPath: path + "-wal")
        try? FileManager.default.removeItem(atPath: path + "-shm")
    }

    func testInitializeAndListTools() throws {
        let initialize = try call([
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": ["protocolVersion": "2025-03-26", "capabilities": [:], "clientInfo": ["name": "test", "version": "0"]]
        ])
        let result = initialize["result"] as? [String: Any]
        XCTAssertEqual(result?["protocolVersion"] as? String, "2025-03-26")

        let listed = try call(["jsonrpc": "2.0", "id": 2, "method": "tools/list"])
        let tools = ((listed["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []
        let names = Set(tools.compactMap { $0["name"] as? String })
        XCTAssertEqual(names, ["list_tasks", "get_task", "create_task", "update_task", "move_task", "bind_session", "delete_task"])
        let instructions = try XCTUnwrap(result?["instructions"] as? String)
        for keyword in ["先找已有任务", "仅在没有对应任务", "同一编号", "同时写 status 和一句话 progress",
                        "真实会话 ID", "切勿编造", "labels", "短的关键信息", "不要放整句进度"] {
            XCTAssertTrue(instructions.contains(keyword), keyword)
        }
        let descriptions = tools.filter { ["create_task", "update_task", "move_task"].contains($0["name"] as? String ?? "") }
        for text in [instructions] + descriptions.map({ $0["description"] as? String ?? "" }) {
            for keyword in ["自动更新", "无需等待用户提醒", "开始", "推进", "一句话", "progress", "in_progress", "for_review", "done"] {
                XCTAssertTrue(text.contains(keyword), "\(keyword) missing from \(text)")
            }
        }
    }

    func testLabelRoundTrip() throws {
        let created = try tool("create_task", ["title": "验证", "labels": ["bug"]]) as? [String: Any]
        XCTAssertEqual(created?["labels"] as? [String], ["bug"])
        _ = try tool("update_task", ["number": 1, "labels": ["docs", "blocked"]])
        let task = try tool("get_task", ["number": 1]) as? [String: Any]
        XCTAssertEqual(task?["labels"] as? [String], ["docs", "blocked"])
        let list = try tool("list_tasks", [:]) as? [[String: Any]]
        XCTAssertEqual(list?.first?["labels"] as? [String], ["docs", "blocked"])
        let cleared = try tool("update_task", ["number": 1, "labels": []]) as? [String: Any]
        XCTAssertEqual(cleared?["labels"] as? [String], [])
    }

    func testStdioSelectsClientEnvironmentAndScopesIdentityToStream() throws {
        let environment = ["CODEX_THREAD_ID": " thread ", "CODEX_SESSION_ID": "old", "CURSOR_CONVERSATION_ID": "chat"]
        var codex = MCPClientContext(environment: environment)
        var cursor = MCPClientContext(environment: environment)
        let request: [String: Any] = ["method": "tools/call", "params": ["name": "create_task", "arguments": ["title": "任务"]], "id": 2]
        _ = codex.prepare(["method": "initialize", "params": ["clientInfo": ["name": "codex_cli_rs"]]])
        _ = cursor.prepare(["method": "initialize", "params": ["clientInfo": ["name": "cursor"]]])
        _ = try call(XCTUnwrap(codex.prepare(request)))
        _ = try call(XCTUnwrap(cursor.prepare(request)))
        _ = try call(request)
        XCTAssertEqual(try store.task(number: 1).session?.id, "thread")
        XCTAssertEqual(try store.task(number: 1).session?.source, .codex)
        XCTAssertEqual(try store.task(number: 2).session?.id, "chat")
        XCTAssertEqual(try store.task(number: 2).session?.source, .cursor)
        XCTAssertNil(try store.task(number: 3).session)
    }

    func testStdioCallMetadataOverridesInitializationAndEnvironment() throws {
        var context = MCPClientContext(environment: ["CODEX_THREAD_ID": "env"])
        _ = context.prepare(["method": "initialize", "params": ["clientInfo": ["name": "codex", "sessionId": "initial"]]])
        for metadata in [["threadId": "current"], [:]] {
            let request = try XCTUnwrap(context.prepare([
                "method": "tools/call", "id": 3,
                "params": ["name": "create_task", "arguments": ["title": "任务"], "_meta": metadata]
            ]))
            _ = try call(request)
        }
        XCTAssertEqual(try store.task(number: 1).session?.id, "current")
        XCTAssertEqual(try store.task(number: 2).session?.id, "initial")
    }

    func testClientNameAndRequestIdentifiersAreNotSessions() throws {
        var context = MCPClientContext(environment: ["CODEX_THREAD_ID": " ", "CURSOR_CONVERSATION_ID": "other"])
        _ = context.prepare(["method": "initialize", "params": ["clientInfo": ["name": "codex", "version": "1"]]])
        XCTAssertNil(context.prepare(["method": "tools/call", "id": 7, "params": ["name": "create_task"]]))
        _ = try tool("create_task", ["title": "未绑定"], metadata: ["progressToken": "token", "session_id": "  "])
        _ = try tool("move_task", ["number": 1, "status": "in_progress"])
        _ = try tool("update_task", ["number": 1, "progress": "准备测试"])
        XCTAssertNil(try store.task(number: 1).session)
    }

    func testMetadataBindsCreateMoveAndUpdateWithoutExtraWrite() throws {
        let metadata = ["session_id": "real", "session_source": "claude-code"]
        _ = try tool("create_task", ["title": "创建", "session_title": "当前会话"], metadata: metadata)
        XCTAssertEqual(try store.task(number: 1).session?.title, "当前会话")
        XCTAssertEqual(try store.task(number: 1).session?.source, .claude)
        _ = try tool("create_task", ["title": "开始"])
        _ = try tool("move_task", ["number": 2, "status": "in_progress", "progress": "开始排查"], metadata: metadata)
        let moved = try store.task(number: 2)
        XCTAssertEqual(moved.status, .inProgress)
        XCTAssertEqual(moved.progress, "开始排查")
        XCTAssertEqual(moved.session?.id, "real")
        _ = try tool("create_task", ["title": "推进"])
        _ = try tool("update_task", ["number": 3, "progress": "已完成排查"], metadata: ["threadId": "another"])
        XCTAssertEqual(try store.task(number: 3).session?.id, "another")
    }

    func testHTTPDoesNotReuseInitializeIdentityOrBindWithoutAnID() throws {
        _ = try call([
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": ["clientInfo": ["name": "codex", "sessionId": "another-client"]]
        ])
        _ = try tool("create_task", ["title": "没有身份", "session_source": "codex"])
        XCTAssertNil(try store.task(number: 1).session)
        _ = try tool("update_task", ["number": 1, "session_id": "  ", "progress": "正在测试"])
        let task = try store.task(number: 1)
        XCTAssertNil(task.session)
        XCTAssertEqual(task.progress, "正在测试")
    }

    func testOrdinaryWritesPreserveBindingEvenWhenAnotherSessionReportsProgress() throws {
        _ = try tool("create_task", [
            "title": "保留原绑定", "session_id": "owner", "session_source": "codex",
            "session_title": "原会话", "session_status": "running"
        ])
        let original = try XCTUnwrap(store.task(number: 1).session)
        let other = ["session_id": "other", "session_source": "cursor"]
        _ = try tool("update_task", ["number": 1, "progress": "第一次更新"])
        XCTAssertEqual(try store.task(number: 1).session, original)
        _ = try tool("update_task", ["number": 1, "progress": "第二次更新"], metadata: other)
        XCTAssertEqual(try store.task(number: 1).session, original)
        _ = try tool("update_task", ["number": 1, "session_title": "另一会话"], metadata: other)
        XCTAssertEqual(try store.task(number: 1).session, original)
        _ = try tool("update_task", ["number": 1, "session_id": "owner", "session_source": "cursor"])
        XCTAssertEqual(try store.task(number: 1).session, original)
        _ = try tool("move_task", ["number": 1, "status": "in_progress", "session_id": "other"])
        XCTAssertEqual(try store.task(number: 1).session, original)
        _ = try tool("update_task", ["number": 1, "session_id": "other", "progress": "第三次更新"])
        let updated = try store.task(number: 1)
        XCTAssertEqual(updated.session, original)
        XCTAssertEqual(updated.status, .inProgress)
        XCTAssertEqual(updated.progress, "第三次更新")
    }

    func testExplicitSessionAndClearWinOverInference() throws {
        let metadata = ["session_id": "auto", "session_source": "codex"]
        _ = try tool("create_task", ["title": "绑定", "session_id": "manual", "session_source": "cursor"], metadata: metadata)
        _ = try tool("move_task", ["number": 1, "status": "in_progress"], metadata: metadata)
        XCTAssertEqual(try store.task(number: 1).session?.id, "manual")
        _ = try tool("bind_session", ["number": 1, "session_id": "new", "session_title": "保留"], metadata: metadata)
        _ = try tool("update_task", ["number": 1, "progress": "已推进", "session_id": NSNull()], metadata: metadata)
        XCTAssertEqual(try store.task(number: 1).session?.id, "new")
        XCTAssertEqual(try store.task(number: 1).session?.title, "保留")
        _ = try tool("update_task", ["number": 1, "clear_session": true], metadata: metadata)
        XCTAssertNil(try store.task(number: 1).session)
    }

    func testCreateMoveAndBindThroughTools() throws {
        let created = try XCTUnwrap(try tool("create_task", [
            "title": "接 MCP",
            "progress": "正在写工具",
            "session_id": "bc-mcp-test",
            "session_source": "cursor"
        ]) as? [String: Any])
        XCTAssertEqual(created["number"] as? Int, 1)
        XCTAssertEqual((created["session"] as? [String: Any])?["id"] as? String, "bc-mcp-test")

        let moved = try XCTUnwrap(try tool("move_task", ["number": 1, "status": "in_progress"]) as? [String: Any])
        XCTAssertEqual(moved["status"] as? String, "in_progress")

        let listed = try tool("list_tasks", ["status": "in_progress"])
        let tasks = listed as? [[String: Any]] ?? []
        XCTAssertEqual(tasks.count, 1)
        XCTAssertEqual(store.tasks.first?.status, .inProgress)
    }

    func testPartialSessionUpdateKeepsExistingMetadata() throws {
        _ = try tool("create_task", [
            "title": "保留会话",
            "session_id": "bc-keep",
            "session_title": "原标题",
            "session_source": "cursor",
            "session_url": "https://cursor.com/agents/bc-keep",
            "session_status": "running"
        ])

        let updated = try XCTUnwrap(try tool("update_task", [
            "number": 1,
            "session_id": "bc-keep",
            "session_status": "idle"
        ]) as? [String: Any])
        let session = try XCTUnwrap(updated["session"] as? [String: Any])
        XCTAssertEqual(session["id"] as? String, "bc-keep")
        XCTAssertEqual(session["title"] as? String, "原标题")
        XCTAssertEqual(session["source"] as? String, "cursor")
        XCTAssertEqual(session["url"] as? String, "https://cursor.com/agents/bc-keep")
        XCTAssertEqual(session["status"] as? String, "idle")

        let renamed = try XCTUnwrap(try tool("update_task", [
            "number": 1,
            "session_title": "新标题"
        ]) as? [String: Any])
        let renamedSession = try XCTUnwrap(renamed["session"] as? [String: Any])
        XCTAssertEqual(renamedSession["id"] as? String, "bc-keep")
        XCTAssertEqual(renamedSession["title"] as? String, "新标题")
        XCTAssertEqual(renamedSession["source"] as? String, "cursor")
        XCTAssertEqual(renamedSession["status"] as? String, "idle")

        let ignoredNulls = try XCTUnwrap(try tool("update_task", [
            "number": 1,
            "session_id": "bc-keep",
            "session_title": NSNull(),
            "session_source": NSNull(),
            "session_url": NSNull(),
            "session_status": NSNull()
        ]) as? [String: Any])
        let kept = try XCTUnwrap(ignoredNulls["session"] as? [String: Any])
        XCTAssertEqual(kept["title"] as? String, "新标题")
        XCTAssertEqual(kept["source"] as? String, "cursor")
        XCTAssertEqual(kept["url"] as? String, "https://cursor.com/agents/bc-keep")
        XCTAssertEqual(kept["status"] as? String, "idle")
    }

    func testMissingTaskIsToolError() throws {
        let response = try call([
            "jsonrpc": "2.0",
            "id": 3,
            "method": "tools/call",
            "params": ["name": "get_task", "arguments": ["number": 99]]
        ])
        XCTAssertNil(response["error"])
        let result = try XCTUnwrap(response["result"] as? [String: Any])
        XCTAssertEqual(result["isError"] as? Bool, true)
        let text = ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(text.contains("找不到这个任务"))
    }

    func testParseErrorKeepsProtocolReply() throws {
        let handled = BoardMCP.handle(Data("not-json".utf8), store: store)
        XCTAssertEqual(handled.status, 200)
        let data = try XCTUnwrap(handled.data)
        let response = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let error = try XCTUnwrap(response["error"] as? [String: Any])
        XCTAssertEqual(error["code"] as? Int, -32700)
    }

    private func tool(_ name: String, _ arguments: [String: Any], metadata: [String: Any] = [:]) throws -> Any {
        let response = try call([
            "jsonrpc": "2.0",
            "id": 9,
            "method": "tools/call",
            "params": ["name": name, "arguments": arguments, "_meta": metadata]
        ])
        let result = response["result"] as? [String: Any]
        XCTAssertEqual(result?["isError"] as? Bool, false)
        let text = ((result?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        return try JSONSerialization.jsonObject(with: Data(text.utf8))
    }

    private func call(_ object: [String: Any]) throws -> [String: Any] {
        let body = try JSONSerialization.data(withJSONObject: object)
        let handled = BoardMCP.handle(body, store: store)
        XCTAssertEqual(handled.status, 200)
        let data = try XCTUnwrap(handled.data)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
