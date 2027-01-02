import XCTest
@testable import Atoll

final class NotchGeometryTests: XCTestCase {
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
