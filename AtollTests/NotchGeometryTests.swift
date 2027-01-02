import XCTest
@testable import Atoll

final class IslandVisibilityTests: XCTestCase {
    func testOnlyCoveringWindowOnIslandDisplayHidesPanel() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let second = IslandVisibility.quartzRect(CGRect(x: -1440, y: 200, width: 1440, height: 900), primaryTop: main.maxY)
        XCTAssertEqual(second.minY, -118)
        XCTAssertFalse(IslandVisibility.coversScreen(second, screen: main))
        XCTAssertTrue(IslandVisibility.coversScreen(second, screen: second))
        XCTAssertTrue(IslandVisibility.coversScreen(main, screen: main))
        // Zoomed to the visible frame, including the area under the notch,
        // is still the desktop. The island stays up.
        let belowNotch = CGRect(x: 0, y: 32, width: 1512, height: 950)
        XCTAssertFalse(IslandVisibility.coversScreen(belowNotch, screen: main))
        XCTAssertFalse(IslandVisibility.coversScreen(main.insetBy(dx: 0, dy: 32), screen: main))
    }
}

final class AlertGeometryTests: XCTestCase {
    private func metrics(hasNotch: Bool) -> NotchMetrics {
        NotchMetrics(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949),
            hasPhysicalNotch: hasNotch,
            notchWidth: 200,
            notchHeight: 32,
            collapsedSize: CGSize(width: 272, height: 36)
        )
    }

    /// The alert island must fit the announcement card at full height:
    /// headline + progress + status row inside 10pt padding is ~71pt.
    /// Budgeting less clips the card's bottom edge (the shape crops the
    /// pinned content layer), which only showed when progress was set.
    func testAlertHeightFitsFullAnnouncementCard() {
        for hasNotch in [true, false] {
            let m = metrics(hasNotch: hasNotch)
            // topInset + header 26 + gap 8 + card 72 + bottom 12.
            XCTAssertEqual(m.alertSize.height, m.topInset + 26 + 8 + 72 + 12)
            XCTAssertGreaterThanOrEqual(m.alertSize.height - m.topInset - 26 - 8 - 12, 71)
        }
    }

    func testAlertIsTargetSizeForAlertingMode() {
        let m = metrics(hasNotch: true)
        XCTAssertEqual(m.targetSize(for: .alerting), m.alertSize)
    }
}
