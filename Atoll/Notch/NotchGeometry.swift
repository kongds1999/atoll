import AppKit

struct NotchMetrics: Equatable {
    var screenFrame: CGRect
    var visibleFrame: CGRect
    var hasPhysicalNotch: Bool
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var collapsedSize: CGSize
    var islandOriginY: CGFloat

    static func current(for screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]) -> NotchMetrics {
        let frame = screen.frame
        let topInset = screen.safeAreaInsets.top
        let hasNotch = topInset > 0
        let menuBarHeight = max(frame.maxY - screen.visibleFrame.maxY, 24)

        let notchWidth: CGFloat
        if hasNotch,
           let left = screen.auxiliaryTopLeftArea?.width,
           let right = screen.auxiliaryTopRightArea?.width {
            notchWidth = max(frame.width - left - right, 160)
        } else {
            notchWidth = 168
        }

        let notchHeight = hasNotch ? topInset : menuBarHeight
        let collapsed = CGSize(width: hasNotch ? notchWidth + 8 : 188, height: hasNotch ? notchHeight : min(menuBarHeight - 4, 28))
        let originY = frame.maxY - collapsed.height

        return NotchMetrics(
            screenFrame: frame,
            visibleFrame: screen.visibleFrame,
            hasPhysicalNotch: hasNotch,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            collapsedSize: collapsed,
            islandOriginY: originY
        )
    }

    func expandedSize(tallestColumn: Int, openColumns: Int, emptyColumns: Int) -> CGSize {
        let emptyWidth: CGFloat = emptyColumns > 0 ? 126 : 0
        let columnWidth: CGFloat = 168
        let gaps = CGFloat(max(openColumns + (emptyColumns > 0 ? 1 : 0) - 1, 0)) * 8
        let fitted = 24 + CGFloat(max(openColumns, 1)) * columnWidth + emptyWidth + gaps
        let width = min(max(fitted, screenFrame.width * 0.62), screenFrame.width - 24)
        // Glanceable mini-board: three cards, the rest scroll inside the column.
        let rows = CGFloat(min(max(tallestColumn, 1), 3))
        let content = 46 + 32 + rows * 90 + 30
        let gapAboveDock: CGFloat = 18
        let available = max(screenFrame.maxY - visibleFrame.minY - gapAboveDock, collapsedSize.height + 96)
        let height = min(max(content, 280), available)
        return CGSize(width: width, height: height)
    }

    func panelFrame(
        expanded: Bool,
        alerting: Bool,
        tallestColumn: Int = 0,
        openColumns: Int = 0,
        emptyColumns: Int = 0
    ) -> CGRect {
        let size: CGSize
        if expanded {
            size = expandedSize(
                tallestColumn: tallestColumn,
                openColumns: openColumns,
                emptyColumns: emptyColumns
            )
        } else if alerting {
            size = CGSize(width: max(collapsedSize.width, 440), height: collapsedSize.height + 82)
        } else {
            size = collapsedSize
        }
        let x = screenFrame.midX - size.width / 2
        let y = screenFrame.maxY - size.height
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
