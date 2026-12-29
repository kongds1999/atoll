import AppKit

struct NotchMetrics: Equatable {
    static let blurPad: CGFloat = 64
    static let inverseRadius: CGFloat = 16
    /// Left wing holds the status mark and stays close to the notch so it does not cover app menus.
    static let collapsedLeftWing: CGFloat = 44
    /// Right wing holds the truncated title and the active count, clear of the camera housing.
    static let collapsedRightWing: CGFloat = 112

    var screenFrame: CGRect
    var visibleFrame: CGRect
    var hasPhysicalNotch: Bool
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var collapsedSize: CGSize
    var islandOriginY: CGFloat

    var collapsedLeftSlot: CGFloat {
        max(Self.collapsedLeftWing - 12, 16)
    }

    var collapsedRightSlot: CGFloat {
        max(Self.collapsedRightWing - 12, 48)
    }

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
        let collapsed = CGSize(
            width: hasNotch ? notchWidth + Self.collapsedLeftWing + Self.collapsedRightWing : 228,
            height: hasNotch ? notchHeight : 32
        )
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

    func contentSize(
        expanded: Bool,
        alerting: Bool,
        tallestColumn: Int = 0,
        openColumns: Int = 0,
        emptyColumns: Int = 0
    ) -> CGSize {
        if expanded {
            let body = expandedSize(
                tallestColumn: tallestColumn,
                openColumns: openColumns,
                emptyColumns: emptyColumns
            )
            // Inverse corners sit outside the board, and a physical notch needs
            // room above the header so the camera housing does not cover it.
            let notchClearance = hasPhysicalNotch ? notchHeight : 0
            return CGSize(
                width: body.width + Self.inverseRadius * 2,
                height: body.height + notchClearance
            )
        }
        if alerting {
            let width = min(max(collapsedSize.width, 440) + Self.inverseRadius * 2, screenFrame.width - 48)
            let notchClearance = hasPhysicalNotch ? notchHeight : 0
            return CGSize(width: width, height: collapsedSize.height + 82 + notchClearance)
        }
        return collapsedSize
    }

    func contentSize(fromPanel panel: CGSize) -> CGSize {
        CGSize(
            width: max(panel.width - Self.blurPad * 2, 0),
            height: max(panel.height - Self.blurPad, 0)
        )
    }

    func panelFrame(
        expanded: Bool,
        alerting: Bool,
        tallestColumn: Int = 0,
        openColumns: Int = 0,
        emptyColumns: Int = 0
    ) -> CGRect {
        let content = contentSize(
            expanded: expanded,
            alerting: alerting,
            tallestColumn: tallestColumn,
            openColumns: openColumns,
            emptyColumns: emptyColumns
        )
        let size = CGSize(
            width: content.width + Self.blurPad * 2,
            height: content.height + Self.blurPad
        )
        let x = screenFrame.midX - size.width / 2
        let y = screenFrame.maxY - size.height
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Island body inside a top-pinned panel. The blur margin stays outside this rect.
    func islandRect(inPanel panel: CGRect) -> CGRect {
        let pad = Self.blurPad
        return CGRect(
            x: panel.minX + pad,
            y: panel.minY + pad,
            width: max(panel.width - pad * 2, 0),
            height: max(panel.height - pad, 0)
        )
    }
}
