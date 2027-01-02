import SwiftUI
import XCTest
@testable import Atoll

final class BoardColumnsTests: XCTestCase {
    func testSearchAndRosterKeepOneEntryPerVisibleActiveTask() {
        let session = AgentSession(id: "shared", title: "共享会话", source: .codex)
        let tasks = TaskStatus.boardOrder.enumerated().map { index, status in
            BoardTask(id: UUID(), number: index + 1, title: "任务", detail: "",
                      progress: status == .inProgress ? "检查接口" : " ", status: status,
                      session: session, createdAt: Date(), updatedAt: Date(),
                      labels: status == .queued ? ["Bug"] : [])
        }
        var unbound = tasks[0]
        unbound.session = nil
        XCTAssertFalse(unbound.appearsInRoster)
        XCTAssertEqual(tasks.filter(\.appearsInRoster).map(\.status), [.queued, .inProgress, .forReview])
        XCTAssertEqual(BoardTask.filtered(tasks, query: " bug ").filter(\.appearsInRoster).map(\.status), [.queued])
        XCTAssertEqual(BoardTask.filtered(tasks, query: "接口").map(\.status), [.inProgress])
        XCTAssertEqual(tasks.map(\.progressSummary), ["排队", "检查接口", "待审阅", "完成", "已取消"])
    }

    func testEmptyColumnsStackOnTheRight() {
        let counts: [TaskStatus: Int] = [
            .queued: 4,
            .inProgress: 2,
            .forReview: 0,
            .done: 3,
            .canceled: 0
        ]
        let groups = BoardColumns().groups(count: { counts[$0] ?? 0 })
        XCTAssertEqual(groups.map(\.collapsed), [false, false, false, true])
        XCTAssertEqual(groups.dropLast().flatMap(\.statuses), [.queued, .inProgress, .done])
        XCTAssertEqual(groups.last?.statuses, [.forReview, .canceled])
    }

    func testExpandedEmptyColumnStaysInBoardOrder() {
        let counts: [TaskStatus: Int] = [
            .queued: 1,
            .inProgress: 1,
            .forReview: 1,
            .done: 1,
            .canceled: 0
        ]
        var columns = BoardColumns()
        columns.toggle(.canceled, count: 0)
        let groups = columns.groups(count: { counts[$0] ?? 0 })
        XCTAssertEqual(groups.map(\.collapsed), [false, false, false, false, false])
        XCTAssertEqual(groups.flatMap(\.statuses), TaskStatus.boardOrder)
    }

    func testNonemptyColumnsCanCollapseAndReopenInOrder() {
        var columns = BoardColumns()
        for status in TaskStatus.boardOrder {
            columns.toggle(status, count: 2)
        }
        XCTAssertEqual(columns.groups { _ in 2 }, [BoardColumnGroup(statuses: TaskStatus.boardOrder, collapsed: true)])
        columns.toggle(.done, count: 2)
        columns.toggle(.queued, count: 2)
        let groups = columns.groups { _ in 2 }
        XCTAssertEqual(groups.map(\.statuses), [[.queued], [.done], [.inProgress, .forReview, .canceled]])
    }

    func testOnlyUntouchedColumnsFollowTaskCountChanges() {
        var columns = BoardColumns()
        columns.toggle(.queued, count: 1)
        columns.toggle(.done, count: 0)
        for count in [0, 2, 0] {
            XCTAssertFalse(columns.isExpanded(.queued, count: count))
            XCTAssertTrue(columns.isExpanded(.done, count: count))
            XCTAssertEqual(columns.isExpanded(.forReview, count: count), count > 0)
        }
    }
}

@MainActor
final class TaskDetailTests: XCTestCase {
    func testEscapeClosesDetailFromNotesAndSearch() async throws {
        let database = try BoardDatabase(path: ":memory:")
        defer { database.close() }
        let store = BoardStore(database: database)
        let task = try store.create(TaskDraft(title: "编辑备注"))
        store.selectedTaskID = task.id
        let host = NSHostingView(rootView: BoardView(store: store, visibility: .constant(.all)))
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 730),
            styleMask: [.titled, .resizable, .nonactivatingPanel], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        for _ in 0..<50 where !window.isKeyWindow {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(window.isKeyWindow)
        host.layoutSubtreeIfNeeded()

        let notes = try XCTUnwrap(textView(in: host))
        XCTAssertTrue(window.makeFirstResponder(notes))
        notes.insertText("备注", replacementRange: notes.selectedRange())
        XCTAssertTrue(window.firstResponder === notes)
        try sendEscape(to: window)
        XCTAssertNil(store.selectedTaskID)

        store.selectedTaskID = task.id
        let search = try XCTUnwrap(window.toolbar?.items.compactMap { $0 as? NSSearchToolbarItem }.first?.searchField)
        XCTAssertTrue(window.makeFirstResponder(search))
        try sendEscape(to: window)
        XCTAssertNil(store.selectedTaskID)
    }

    private func textView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView, text.isEditable, !text.isFieldEditor { return text }
        for child in view.subviews {
            if let text = textView(in: child) { return text }
        }
        return nil
    }

    private func sendEscape(to window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        ))
        NSApp.sendEvent(event)
    }
}

final class NotchGeometryTests: XCTestCase {
    /// 14" notched MacBook Pro class geometry: 1512x982, 38pt notch.
    private func notchedMetrics() -> NotchMetrics {
        NotchMetrics(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 70, width: 1512, height: 874),
            hasPhysicalNotch: true,
            notchWidth: 200,
            notchHeight: 38,
            collapsedSize: CGSize(width: 272, height: 42) // notch 200 + 72 of wing, 38 + 4
        )
    }

    func testHoverOnlyBreathesOutALittle() {
        let metrics = notchedMetrics()
        let hover = metrics.targetSize(for: .hover)
        // Alcove-style: a hint of life around the notch, not an opening.
        XCTAssertGreaterThan(hover.width, metrics.collapsedSize.width)
        XCTAssertLessThanOrEqual(hover.width - metrics.collapsedSize.width, 40)
        XCTAssertGreaterThan(hover.height, metrics.collapsedSize.height)
        XCTAssertLessThanOrEqual(hover.height - metrics.collapsedSize.height, 10)
    }

    func testCollapsedIsBarelyWiderThanTheNotch() {
        let metrics = notchedMetrics()
        // Notch plus one small symmetric wing per side, a touch taller
        // than the housing — not the old long bar with title and count.
        XCTAssertEqual(metrics.collapsedSize.width, metrics.notchWidth + 72)
        XCTAssertEqual(metrics.collapsedSize.height, metrics.notchHeight + 4)
    }

    func testPeekStaysCompact() {
        let metrics = notchedMetrics()
        let peek = metrics.targetSize(for: .peek, peekRows: 3)
        XCTAssertLessThanOrEqual(peek.width, metrics.screenFrame.width - 48)
        XCTAssertEqual(peek.width, 500, accuracy: 1)
    }

    func testPeekContentInsets() {
        XCTAssertGreaterThanOrEqual(NotchMetrics.peekHorizontalInset, 20)
        XCTAssertGreaterThanOrEqual(NotchMetrics.peekRowInset, 8)
        XCTAssertGreaterThanOrEqual(NotchMetrics.peekHorizontalInset + NotchMetrics.peekRowInset,
                                    NotchMetrics.peekBottomRadius)
    }

    func testPeekHeightGrowsWithRows() {
        let metrics = notchedMetrics()
        let one = metrics.peekSize(rows: 1).height
        let two = metrics.peekSize(rows: 2).height
        let three = metrics.peekSize(rows: 3).height
        XCTAssertEqual(metrics.peekSize(rows: 0).height, one)
        XCTAssertTrue((40...42).contains(NotchMetrics.peekRowHeight))
        XCTAssertEqual(one, metrics.topInset + NotchMetrics.peekHeaderHeight + NotchMetrics.peekSpacing
                       + NotchMetrics.peekRowHeight + NotchMetrics.peekBottomInset)
        XCTAssertEqual(two, one + NotchMetrics.peekRowHeight)
        XCTAssertEqual(three, two + NotchMetrics.peekRowHeight)
        // Rows past the cap do not keep growing the island.
        XCTAssertEqual(metrics.peekSize(rows: 9).height, three)
    }

    func testAlertAndPeekAreTheSameSizeClass() {
        let metrics = notchedMetrics()
        let peek = metrics.targetSize(for: .peek, peekRows: 3)
        let alert = metrics.targetSize(for: .alerting)
        XCTAssertLessThan(abs(peek.width - alert.width), 80)
    }

    func testPanelIsFixedAndContainsEveryMode() {
        let metrics = notchedMetrics()
        let panel = metrics.panelFrame()
        // Top edge flush with the screen, horizontally centred.
        XCTAssertEqual(panel.maxY, metrics.screenFrame.maxY)
        XCTAssertEqual(panel.midX, metrics.screenFrame.midX)
        // Every mode's island fits inside the one fixed panel, with the
        // shadow pad to spare on the sides and bottom.
        let sizes = [
            metrics.targetSize(for: .collapsed),
            metrics.targetSize(for: .hover),
            metrics.targetSize(for: .peek, peekRows: 3),
            metrics.targetSize(for: .alerting)
        ]
        for size in sizes {
            XCTAssertLessThanOrEqual(size.width + NotchMetrics.shadowPad * 2, panel.width)
            XCTAssertLessThanOrEqual(size.height + NotchMetrics.shadowPad, panel.height)
            let rect = metrics.islandRect(inPanel: panel, size: size)
            XCTAssertEqual(rect.maxY, panel.maxY)
            XCTAssertEqual(rect.midX, panel.midX)
        }
    }
}
