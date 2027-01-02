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

    func testLabelsMigrateFromV2AndSurviveReopen() throws {
        let original = try database.create(TaskDraft(title: "已有任务", progress: "检查迁移"))
        database.close()
        let old = try SQLiteDatabase(path: path)
        try old.execute("ALTER TABLE tasks DROP COLUMN labels; UPDATE meta SET value='2' WHERE key='schema_version';")
        old.close()
        database = try BoardDatabase(path: path)
        let migrated = try database.task(id: original.id)
        XCTAssertEqual(migrated.title, original.title)
        XCTAssertEqual(migrated.labels, [])
        let next = try database.create(TaskDraft(title: "新任务", labels: [" bug ", "bug", "文档"]))
        XCTAssertEqual(next.number, original.number + 1)
        XCTAssertEqual(next.labels, ["bug", "文档"])
        _ = try database.update(id: original.id, patch: TaskPatch(labels: ["docs"]))
        _ = try database.update(id: original.id, patch: TaskPatch(status: .done))
        database.close()
        database = try BoardDatabase(path: path)
        let saved = try database.task(number: original.number)
        XCTAssertEqual(saved.labels, ["docs"])
        XCTAssertEqual(saved.progressSummary, "检查迁移")
        XCTAssertEqual(try database.allTasks().last?.labels, next.labels)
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

        let (review, reviewEvent) = try database.update(id: task.id, patch: TaskPatch(status: .forReview))
        XCTAssertEqual(review.status, TaskStatus.forReview)
        XCTAssertEqual(reviewEvent?.shouldAnnounce, true)
        XCTAssertEqual(reviewEvent?.message, "\(task.displayNumber) 待审阅")
        XCTAssertEqual(reviewEvent?.announcementHeadline(for: review), "\(task.displayNumber) 待审阅 · 做看板")

        let (done, doneEvent) = try database.update(id: task.id, patch: TaskPatch(status: .done))
        XCTAssertEqual(done.status, TaskStatus.done)
        XCTAssertEqual(doneEvent?.shouldAnnounce, true)
        XCTAssertEqual(doneEvent?.message, "\(task.displayNumber) 已完成")
        XCTAssertEqual(doneEvent?.announcementHeadline(for: done), "\(task.displayNumber) 已完成 · 做看板")

        let fetched = try database.task(number: task.number)
        XCTAssertEqual(fetched.session?.url, "https://cursor.com/agents/bc-test-session")
    }

    func testCLIUpdateOnlyBindsUnboundTask() throws {
        let task = try database.create(TaskDraft(title: "CLI"))
        let json = #"{"status":"in_progress","sessionIfUnbound":{"id":"thread","title":"thread","source":"codex","lastActivityAt":"2027-01-01T12:00:00Z"}}"#
        var patch = try JSONDecoder.atoll.decode(TaskPatch.self, from: Data(json.utf8))
        let (started, _) = try database.update(id: task.id, patch: patch)
        XCTAssertEqual(started.session?.id, "thread")
        XCTAssertEqual(started.status, .inProgress)
        patch.sessionIfUnbound?.id = "other"
        let (updated, _) = try database.update(id: task.id, patch: patch)
        XCTAssertEqual(updated.session?.id, "thread")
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

    func testAlertLandsWhereThePointerIs() {
        // No pointer on the island: the alert shuts fully.
        XCTAssertFalse(
            IslandAlertRestore.shouldExpand(pointerOverLiveIsland: false)
        )
        // Pointer resting on the island: it stays open as the peek glance.
        XCTAssertTrue(
            IslandAlertRestore.shouldExpand(pointerOverLiveIsland: true)
        )
        XCTAssertEqual(
            IslandAlertRestore.restoreMode(pointerOverLiveIsland: true),
            .peek
        )
    }

    func testAlertInterruptedHoverReturnsToHover() {
        // An alert must not promote a hover into a peek unasked.
        XCTAssertEqual(
            IslandAlertRestore.restoreMode(wasHovering: true, pointerOverLiveIsland: true),
            .hover
        )
        XCTAssertEqual(
            IslandAlertRestore.restoreMode(wasHovering: true, pointerOverLiveIsland: false),
            .collapsed
        )
    }

    func testInboxAcceptsBareDraftAndPatchEnvelope() throws {
        let draftJSON = """
        {"title":"inbox 投递","progress":"从 JSON 创建","session":{"id":"bc-inbox","title":"Inbox","source":"grok-build"}}
        """.data(using: .utf8)!
        guard case .create(let draft) = try InboxParser.payload(from: draftJSON) else {
            return XCTFail("bare draft should create a task")
        }
        XCTAssertEqual(draft.title, "inbox 投递")
        XCTAssertEqual(draft.session?.id, "bc-inbox")

        let envelopeJSON = """
        {"draft":{"title":"信封创建","status":"queued"}}
        """.data(using: .utf8)!
        guard case .create(let enveloped) = try InboxParser.payload(from: envelopeJSON) else {
            return XCTFail("draft envelope should create a task")
        }
        XCTAssertEqual(enveloped.title, "信封创建")

        let patchJSON = """
        {"number":12,"patch":{"status":"for_review","progress":"等待审阅"}}
        """.data(using: .utf8)!
        guard case .update(let number, let patch) = try InboxParser.payload(from: patchJSON) else {
            return XCTFail("numbered envelope should update a task")
        }
        XCTAssertEqual(number, 12)
        XCTAssertEqual(patch.status, .forReview)
        XCTAssertEqual(patch.progress, "等待审阅")

        let partial = #"{"title":"#.data(using: .utf8)!
        XCTAssertThrowsError(try InboxParser.payload(from: partial))
    }

    func testInboxStampChangesWhenAFileIsReplaced() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("atoll-inbox-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let file = directory.appendingPathComponent("task.json")
        try #"{"title":"第一份"}"#.write(to: file, atomically: true, encoding: .utf8)
        let first = try XCTUnwrap(InboxFileStamp.read(file))

        try FileManager.default.removeItem(at: file)
        try #"{"title":"第二份","progress":"替换"}"#.write(to: file, atomically: true, encoding: .utf8)
        let second = try XCTUnwrap(InboxFileStamp.read(file))

        XCTAssertNotEqual(first, second)
        XCTAssertEqual(InboxFileStamp.read(file), second)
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
