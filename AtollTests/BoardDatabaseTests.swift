import XCTest
@testable import Atoll

final class BoardDatabaseTests: XCTestCase {
    private var database: BoardDatabase!
    private var path: String!

    override func setUpWithError() throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("atoll-\(UUID().uuidString).sqlite").path
        database = try BoardDatabase(path: path)
    }

    override func tearDownWithError() throws {
        database.close()
        try? FileManager.default.removeItem(atPath: path)
        try? FileManager.default.removeItem(atPath: path + "-wal")
        try? FileManager.default.removeItem(atPath: path + "-shm")
    }

    func testNumbersAreStableAndMonotonic() throws {
        let first = try database.create(TaskDraft(title: "第一个"))
        let second = try database.create(TaskDraft(title: "第二个"))
        XCTAssertEqual(first.number, 1)
        XCTAssertEqual(second.number, 2)
        XCTAssertEqual(first.displayNumber, "#001")
        try database.delete(id: first.id)
        let third = try database.create(TaskDraft(title: "第三个"))
        XCTAssertEqual(third.number, 3)
    }

    func testSessionBindingAndStatusEvent() throws {
        let session = AgentSession(
            id: "bc-test-session",
            title: "看板会话",
            source: .grokBuild,
            url: "https://cursor.com/agents/bc-test-session",
            status: "running",
            lastActivityAt: Date()
        )
        let task = try database.create(TaskDraft(title: "做看板", session: session))
        XCTAssertEqual(task.session?.id, "bc-test-session")

        let (updated, event) = try database.update(id: task.id, patch: TaskPatch(progress: "正在写存储层", status: .inProgress))
        XCTAssertEqual(updated.status, TaskStatus.inProgress)
        XCTAssertEqual(updated.progress, "正在写存储层")
        XCTAssertEqual(event?.kind, "status")
        XCTAssertEqual(event?.fromStatus, TaskStatus.queued)
        XCTAssertEqual(event?.toStatus, TaskStatus.inProgress)

        let fetched = try database.task(number: task.number)
        XCTAssertEqual(fetched.session?.url, "https://cursor.com/agents/bc-test-session")
    }
}
