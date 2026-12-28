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
