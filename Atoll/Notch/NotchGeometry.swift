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

    var collapsedLeftSlot: CGFloat {
        max(Self.collapsedLeftWing - 12, 16)
    }

    var collapsedRightSlot: CGFloat {
        max(Self.collapsedRightWing - 12, 48)
    }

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
        let collapsed = CGSize(
            width: hasNotch ? notchWidth + Self.collapsedLeftWing + Self.collapsedRightWing : 228,
            height: hasNotch ? notchHeight : 32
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
    /// notch — wider and taller, same content — so it reads as alive
    /// without opening anything.
    var hoverSize: CGSize {
        CGSize(
            width: min(collapsedSize.width + 28, screenFrame.width - 24),
            height: collapsedSize.height + 6
        )
    }

    /// Compact glance anchored to the notch. Width stays in the same class
    /// as an alert (about 500pt, never past screen width - 48); height is
    /// derived from the visible priority rows (0 rows still reserves one
    /// empty-state row) instead of a fixed board.
    func peekSize(rows: Int) -> CGSize {
        let width = min(468 + Self.inverseRadius * 2, screenFrame.width - 48)
        let visibleRows = CGFloat(min(max(rows, 1), 3))
        // topInset + header 26 (the open-board button sets the height)
        // + gap 10 + rows (38 each, 6 apart) + gap 10 + footer 16
        // + bottom pad 12.
        let height = topInset + 26 + 10
            + visibleRows * 38 + (visibleRows - 1) * 6
            + 10 + 16 + 12
        return CGSize(width: width, height: height)
    }

    var alertSize: CGSize {
        let width = min(max(collapsedSize.width, 468) + Self.inverseRadius * 2, screenFrame.width - 48)
        // topInset + header 26 + gap 8 + announcement card ~64 + bottom 12.
        let height = topInset + 26 + 8 + 64 + 12
        return CGSize(width: width, height: height)
    }

    func expandedSize(tallestColumn: Int, openColumns: Int, emptyColumns: Int) -> CGSize {
        let emptyWidth: CGFloat = emptyColumns > 0 ? 126 : 0
        let columnWidth: CGFloat = 176
        let gaps = CGFloat(max(openColumns + (emptyColumns > 0 ? 1 : 0) - 1, 0)) * 8
        let columnsWidth = CGFloat(max(openColumns, 1)) * columnWidth + emptyWidth + gaps
        // Content padding is inverseRadius + 12 on each side. Fit the
        // columns that actually exist — no screen-fraction floor, so a
        // one-column board stays a small island — capped at 980.
        let fitted = columnsWidth + (Self.inverseRadius + 12) * 2
        let width = min(max(fitted, 380), min(screenFrame.width - 24, 980))
        // Glanceable mini-board: three cards, the rest scroll inside the
        // column. Column height = padding 16 + column header ~16 + gap 8
        // + cards (~84 each, 6 apart); island adds topInset, the 26pt
        // header row, a 10pt gap and 12pt bottom padding.
        let rows = CGFloat(min(max(tallestColumn, 1), 3))
        let columnHeight = 16 + 16 + 8 + rows * 84 + (rows - 1) * 6
        let content = topInset + 26 + 10 + columnHeight + 12
        let gapAboveDock: CGFloat = 18
        let available = max(screenFrame.maxY - visibleFrame.minY - gapAboveDock, collapsedSize.height + 96)
        let height = min(max(content, 260), available)
        return CGSize(width: width, height: height)
    }

    /// The island size a mode morphs to. Store-derived counts only matter
    /// for peek (priority rows) and expanded (columns).
    func targetSize(
        for mode: IslandMode,
        peekRows: Int = 0,
        tallestColumn: Int = 0,
        openColumns: Int = 0,
        emptyColumns: Int = 0
    ) -> CGSize {
        switch mode {
        case .collapsed:
            return collapsedSize
        case .hover:
            return hoverSize
        case .peek:
            return peekSize(rows: peekRows)
        case .alerting:
            return alertSize
        case .expanded:
            return expandedSize(
                tallestColumn: tallestColumn,
                openColumns: openColumns,
                emptyColumns: emptyColumns
            )
        }
    }

    // MARK: - Fixed panel

    /// Largest island the panel must ever contain: full expanded width,
    /// and the expanded height with a full three-card column (which is
    /// already capped above the Dock).
    var maxIslandSize: CGSize {
        CGSize(
            width: min(screenFrame.width - 24, 980),
            height: expandedSize(tallestColumn: 3, openColumns: 1, emptyColumns: 0).height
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
