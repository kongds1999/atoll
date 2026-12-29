import AppKit

struct NotchMetrics: Equatable {
    static let blurPad: CGFloat = 64
    static let inverseRadius: CGFloat = 16
    /// Left wing holds the app icon and stays close to the notch so it does not cover app menus.
    static let collapsedLeftWing: CGFloat = 44
    /// Right wing holds the truncated title and the active count, clear of the camera housing.
    static let collapsedRightWing: CGFloat = 112

    var screenFrame: CGRect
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
            hasPhysicalNotch: hasNotch,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            collapsedSize: collapsed,
            islandOriginY: originY
        )
    }

    func expandedBodySize() -> CGSize {
        CGSize(width: min(392, screenFrame.width - 80), height: 252)
    }

    func alertingBodySize() -> CGSize {
        CGSize(width: min(max(collapsedSize.width, 368), screenFrame.width - 80), height: 84)
    }

    func contentSize(expanded: Bool, alerting: Bool) -> CGSize {
        if expanded {
            let body = expandedBodySize()
            return CGSize(width: body.width + Self.inverseRadius * 2, height: body.height)
        }
        if alerting {
            let body = alertingBodySize()
            return CGSize(width: body.width + Self.inverseRadius * 2, height: body.height)
        }
        return collapsedSize
    }

    func contentSize(fromPanel panel: CGSize) -> CGSize {
        CGSize(
            width: max(panel.width - Self.blurPad * 2, 0),
            height: max(panel.height - Self.blurPad, 0)
        )
    }

    func panelFrame(expanded: Bool, alerting: Bool) -> CGRect {
        let content = contentSize(expanded: expanded, alerting: alerting)
        let size = CGSize(
            width: content.width + Self.blurPad * 2,
            height: content.height + Self.blurPad
        )
        let x = screenFrame.midX - size.width / 2
        let y = screenFrame.maxY - size.height
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
