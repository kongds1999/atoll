import AppKit

/// Island geometry for the fixed-panel architecture (v2).
///
/// The panel is created once at the largest size the island can reach and
/// never resizes afterwards; every morph happens inside SwiftUI, where a
/// single shape's frame and corner radii spring between the per-mode target
/// sizes below. This is the approach DynamicNotchKit / NotchKit use, and it
/// removes both the per-frame `NSPanel` resizing and the backdrop-blur halo
/// that made v1 stutter and leave a gap at the top edge.
///
/// All sizes here are *island* sizes: the full black shape, including the
/// inverse corners that flare out to the screen's top edge. Content insets
/// (see `topInset`) are counted exactly once, inside these sizes.
struct NotchMetrics: Equatable {
    /// Transparent margin around the island inside the fixed panel, sized
    /// for the SwiftUI shadow (radius 18, y offset 6). No pad at the top:
    /// the shape's top edge is flush with the screen's top edge.
    static let shadowPad: CGFloat = 36
    /// Inverse (concave) top corner radius for the open modes. Every mode
    /// flares into the screen's top edge this way — Alcove-style, no
    /// convex pill corners at the top in any mode.
    static let inverseRadius: CGFloat = 16
    /// Symmetric wing on each side of the notch in the collapsed island:
    /// just enough room for the status dot on the left and, on hover, the
    /// active count on the right. The collapsed island is the notch plus
    /// a hint of wing, not a long bar.
    static let compactWing: CGFloat = 36

    var screenFrame: CGRect
    var visibleFrame: CGRect
    var hasPhysicalNotch: Bool
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var collapsedSize: CGSize

    /// Distance from the island's top edge to open content. Counted once:
    /// the camera housing height plus a small gap, or a plain inset on
    /// notch-less screens. (v1 added notch clearance on top of a separate
    /// top pad, which is where the visible gap above the header came from.)
    var topInset: CGFloat {
        hasPhysicalNotch ? notchHeight + 8 : 12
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
        // Collapsed is the notch plus one small wing per side, and a
        // touch taller than the housing so the shape reads as an island
        // around it. Without a notch the same formula gives a 240x32
        // pill (168 fallback notch + 72 of wing).
        let collapsed = CGSize(
            width: notchWidth + Self.compactWing * 2,
            height: hasNotch ? notchHeight + 4 : 32
        )

        return NotchMetrics(
            screenFrame: frame,
            visibleFrame: screen.visibleFrame,
            hasPhysicalNotch: hasNotch,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            collapsedSize: collapsed
        )
    }

    // MARK: - Per-mode island sizes

    /// Alcove-style hover: the island breathes out a little around the
    /// notch — wider and taller, status dot unmoved, active count fades
    /// into the right wing — so it reads as alive without opening
    /// anything.
    var hoverSize: CGSize {
        CGSize(
            width: min(collapsedSize.width + 28, screenFrame.width - 24),
            height: collapsedSize.height + 6
        )
    }

    static let peekHeaderHeight: CGFloat = 22
    static let peekRowHeight: CGFloat = 42
    static let peekHorizontalInset: CGFloat = 24
    static let peekRowInset: CGFloat = 8
    static let peekSpacing: CGFloat = 8
    static let peekBottomRadius: CGFloat = 32
    // The centered two-line label adds about 5pt below the subtitle.
    static let peekBottomInset: CGFloat = 15

    /// Compact glance anchored to the notch. Width stays in the same class
    /// as an alert (about 500pt, never past screen width - 48); height is
    /// derived from the visible priority rows (0 rows still reserves one
    /// empty-state row) instead of a fixed board.
    func peekSize(rows: Int) -> CGSize {
        let width = min(468 + Self.inverseRadius * 2, screenFrame.width - 48)
        let visibleRows = CGFloat(min(max(rows, 1), 3))
        let listHeight = visibleRows * Self.peekRowHeight
        let height = topInset + Self.peekHeaderHeight + Self.peekSpacing
            + listHeight + Self.peekBottomInset
        return CGSize(width: width, height: height)
    }

    var alertSize: CGSize {
        let width = min(max(collapsedSize.width, 468) + Self.inverseRadius * 2, screenFrame.width - 48)
        // topInset + header 26 + gap 8 + announcement card 72 + bottom 12.
        // Card at full height: padding 10*2 + headline (13pt, ~16)
        // + spacing 3 + progress (12pt, ~15) + spacing 3 + status row
        // (11pt, ~14) = ~71. Budgeting 64 clipped the card's bottom
        // edge whenever progress was present.
        let height = topInset + 26 + 8 + 72 + 12
        return CGSize(width: width, height: height)
    }

    /// The island size a mode morphs to. The only store-derived count
    /// that matters is peek's priority rows: the island has exactly one
    /// open page (the glance); the full board lives in the main window.
    func targetSize(for mode: IslandMode, peekRows: Int = 0) -> CGSize {
        switch mode {
        case .collapsed:
            return collapsedSize
        case .hover:
            return hoverSize
        case .peek:
            return peekSize(rows: peekRows)
        case .alerting:
            return alertSize
        }
    }

    // MARK: - Fixed panel

    /// Largest island the panel must ever contain: the full peek glance
    /// (three rows) or an alert, whichever is bigger per axis. With the
    /// island's single open page this is about 500pt wide — the panel
    /// shrank a lot when the in-island board went away.
    var maxIslandSize: CGSize {
        let peek = peekSize(rows: 3)
        let alert = alertSize
        return CGSize(
            width: max(peek.width, alert.width),
            height: max(peek.height, alert.height)
        )
    }

    /// Fixed panel size, independent of mode: the largest island plus
    /// shadow room on the sides and bottom, none at the top.
    var panelSize: CGSize {
        CGSize(
            width: maxIslandSize.width + Self.shadowPad * 2,
            height: maxIslandSize.height + Self.shadowPad
        )
    }

    /// Panel frame in screen coordinates (AppKit, bottom-left origin):
    /// horizontally centred, top edge flush with the screen's top edge.
    /// Set once at launch and again only when screen parameters change.
    func panelFrame() -> CGRect {
        let size = panelSize
        return CGRect(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// Island body rect in screen coordinates for a given island size:
    /// top-centred inside the panel. This is the single coordinate
    /// conversion hover, click, scroll and mouse-passthrough all share.
    /// AppKit screen coordinates have a bottom-left origin, so the island
    /// hangs from `panel.maxY` downwards.
    func islandRect(inPanel panel: CGRect, size: CGSize) -> CGRect {
        CGRect(
            x: panel.midX - size.width / 2,
            y: panel.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}
