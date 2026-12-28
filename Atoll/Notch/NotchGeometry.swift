import AppKit

struct NotchMetrics: Equatable {
    var screenFrame: CGRect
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
            hasPhysicalNotch: hasNotch,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            collapsedSize: collapsed,
            islandOriginY: originY
        )
    }

    func expandedSize(taskCount: Int, groupCount: Int) -> CGSize {
        let width = min(max(screenFrame.width * 0.48, 560), screenFrame.width - 32)
        let rows = CGFloat(max(taskCount, 1))
        let groups = CGFloat(max(groupCount, 1))
        let content = 58 + 42 + groups * 24 + rows * 28 + 56
        let height = min(max(content, 280), screenFrame.height - 28)
        return CGSize(width: width, height: height)
    }

    func panelFrame(expanded: Bool, alerting: Bool, taskCount: Int = 0, groupCount: Int = 0) -> CGRect {
        let size: CGSize
        if expanded {
            size = expandedSize(taskCount: taskCount, groupCount: groupCount)
        } else if alerting {
            size = CGSize(width: max(collapsedSize.width, 320), height: collapsedSize.height + 36)
        } else {
            size = collapsedSize
        }
        let x = screenFrame.midX - size.width / 2
        let y = screenFrame.maxY - size.height
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
