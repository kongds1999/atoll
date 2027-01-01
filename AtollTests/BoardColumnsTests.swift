import XCTest
@testable import Atoll

final class BoardColumnsTests: XCTestCase {
    func testEmptyColumnsStackOnTheRight() {
        let counts: [TaskStatus: Int] = [
            .queued: 4,
            .inProgress: 2,
            .forReview: 0,
            .done: 3,
            .canceled: 0
        ]
        let groups = BoardColumns.groups(count: { counts[$0] ?? 0 })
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
        let groups = BoardColumns.groups(count: { counts[$0] ?? 0 }, expandedEmpty: [.canceled])
        XCTAssertEqual(groups.map(\.collapsed), [false, false, false, false, false])
        XCTAssertEqual(groups.flatMap(\.statuses), TaskStatus.boardOrder)
    }

    func testIslandKeepsEmptyColumnsOffTheOpenRow() {
        let counts: [TaskStatus: Int] = [
            .queued: 4,
            .inProgress: 2,
            .forReview: 1,
            .done: 3,
            .canceled: 0
        ]
        let split = BoardColumns.islandSplit(count: { counts[$0] ?? 0 })
        XCTAssertEqual(split.open, [.queued, .inProgress, .forReview, .done])
        XCTAssertEqual(split.empty, [.canceled])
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
            collapsedSize: CGSize(width: 356, height: 38),
            islandOriginY: 944
        )
    }

    func testPeekStaysCompactAndNarrowerThanMultiColumnBoard() {
        let metrics = notchedMetrics()
        let peek = metrics.contentSize(expanded: false, alerting: false, peek: true, peekRows: 3)
        let board = metrics.contentSize(
            expanded: true,
            alerting: false,
            tallestColumn: 3,
            openColumns: 4,
            emptyColumns: 1
        )
        XCTAssertLessThanOrEqual(peek.width, metrics.screenFrame.width - 48)
        XCTAssertLessThan(peek.width, board.width)
    }

    func testPeekHeightGrowsWithRows() {
        let metrics = notchedMetrics()
        let one = metrics.peekSize(rows: 1).height
        let two = metrics.peekSize(rows: 2).height
        let three = metrics.peekSize(rows: 3).height
        XCTAssertLessThan(one, two)
        XCTAssertLessThan(two, three)
        // Rows past the cap do not keep growing the island.
        XCTAssertEqual(metrics.peekSize(rows: 9).height, three)
    }

    func testSingleColumnBoardHasNoScreenFractionFloor() {
        let metrics = notchedMetrics()
        let board = metrics.contentSize(
            expanded: true,
            alerting: false,
            tallestColumn: 1,
            openColumns: 1,
            emptyColumns: 4
        )
        XCTAssertLessThan(board.width, metrics.screenFrame.width * 0.62)
    }

    func testAlertAndPeekAreTheSameSizeClass() {
        let metrics = notchedMetrics()
        let peek = metrics.contentSize(expanded: false, alerting: false, peek: true, peekRows: 3)
        let alert = metrics.contentSize(expanded: false, alerting: true)
        XCTAssertLessThan(abs(peek.width - alert.width), 80)
    }
}
