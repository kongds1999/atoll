import XCTest
@testable import Atoll

@MainActor
final class BoardMCPTests: XCTestCase {
    private var database: BoardDatabase!
    private var store: BoardStore!
    private var path: String!

    override func setUpWithError() throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("atoll-mcp-\(UUID().uuidString).sqlite").path
        database = try BoardDatabase(path: path)
        store = BoardStore(database: database)
    }

    override func tearDownWithError() throws {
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

    private func tool(_ name: String, _ arguments: [String: Any]) throws -> Any {
        let response = try call([
            "jsonrpc": "2.0",
            "id": 9,
            "method": "tools/call",
            "params": ["name": name, "arguments": arguments]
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
