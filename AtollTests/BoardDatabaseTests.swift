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
        XCTAssertEqual(event?.shouldAnnounce, false)

        let (done, doneEvent) = try database.update(id: task.id, patch: TaskPatch(status: .done))
        XCTAssertEqual(done.status, TaskStatus.done)
        XCTAssertEqual(doneEvent?.shouldAnnounce, true)
        XCTAssertEqual(doneEvent?.message, "\(task.displayNumber) 已完成")
        XCTAssertEqual(doneEvent?.announcementHeadline(for: done), "\(task.displayNumber) 已完成 · 做看板")

        let fetched = try database.task(number: task.number)
        XCTAssertEqual(fetched.session?.url, "https://cursor.com/agents/bc-test-session")
    }

    func testNotesAndUnknownAgentFallback() throws {
        let session = AgentSession(
            id: "codex-1",
            title: "Codex 会话",
            source: .codex,
            url: nil,
            status: "running",
            lastActivityAt: Date()
        )
        let task = try database.create(TaskDraft(title: "接 Codex", detail: "先记下验收点", session: session))
        XCTAssertEqual(task.detail, "先记下验收点")
        XCTAssertEqual(task.session?.source, .codex)

        let (updated, _) = try database.update(id: task.id, patch: TaskPatch(detail: "补了一条备注"))
        XCTAssertEqual(updated.detail, "补了一条备注")

        XCTAssertEqual(SessionSource.parse("openai-codex"), .codex)
        XCTAssertEqual(SessionSource.parse("claude-code"), .claude)
        XCTAssertEqual(SessionSource.parse("some-new-agent"), .custom)
    }

    func testCollapsedAlertDoesNotExpandFromBoardBounds() {
        XCTAssertFalse(
            IslandAlertRestore.shouldExpand(
                wasExpanded: false,
                pointerOverLiveIsland: false,
                pointerOverRestoreRect: true
            )
        )
        XCTAssertTrue(
            IslandAlertRestore.shouldExpand(
                wasExpanded: false,
                pointerOverLiveIsland: true,
                pointerOverRestoreRect: false
            )
        )
    }

    func testExpandedAlertRestoresFromCapturedBoardBounds() {
        XCTAssertTrue(
            IslandAlertRestore.shouldExpand(
                wasExpanded: true,
                pointerOverLiveIsland: false,
                pointerOverRestoreRect: true
            )
        )
        XCTAssertFalse(
            IslandAlertRestore.shouldExpand(
                wasExpanded: true,
                pointerOverLiveIsland: false,
                pointerOverRestoreRect: false
            )
        )
    }

    func testAnnouncementTitleIsClipped() {
        XCTAssertEqual(BoardTask.clippedAnnouncementTitle("短标题"), "短标题")
        let long = String(repeating: "题", count: BoardTask.announcementTitleLimit + 6)
        let clipped = BoardTask.clippedAnnouncementTitle(long)
        XCTAssertEqual(clipped.count, BoardTask.announcementTitleLimit)
        XCTAssertTrue(clipped.hasSuffix("…"))
        XCTAssertEqual(String(clipped.dropLast()), String(repeating: "题", count: BoardTask.announcementTitleLimit - 1))
    }
}
