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
