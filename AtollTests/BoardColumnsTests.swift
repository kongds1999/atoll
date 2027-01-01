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
            collapsedSize: CGSize(width: 356, height: 38)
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

    func testPeekStaysCompactAndNarrowerThanMultiColumnBoard() {
        let metrics = notchedMetrics()
        let peek = metrics.targetSize(for: .peek, peekRows: 3)
        let board = metrics.targetSize(
            for: .expanded,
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
        let board = metrics.targetSize(
            for: .expanded,
            tallestColumn: 1,
            openColumns: 1,
            emptyColumns: 4
        )
        XCTAssertLessThan(board.width, metrics.screenFrame.width * 0.62)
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
            metrics.targetSize(for: .alerting),
            metrics.targetSize(for: .expanded, tallestColumn: 3, openColumns: 5, emptyColumns: 0)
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
