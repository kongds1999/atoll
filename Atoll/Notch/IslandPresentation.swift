import Foundation
import Observation

/// Shared island state between the controller (AppKit: panel, monitors)
/// and the view (SwiftUI: shape morph, content layers).
///
/// v2 keeps this deliberately small. The panel never resizes, so there is
/// no morph progress to derive from a panel frame: SwiftUI animates the
/// shape between the target sizes below, and the only size flowing back
/// is `currentSize`, used for hit testing and pointer tracking.
@MainActor
@Observable
final class IslandPresentation {
    var mode: IslandMode = .collapsed
    var metrics: NotchMetrics

    /// Island size for the current mode — what the shape morphs to.
    var targetSize: CGSize
    /// Pinned layout sizes for the open content layers. Each layer keeps
    /// its mode's size and is clipped by the morphing shape, so content
    /// never relayouts (or scales) mid-morph.
    var peekSize: CGSize
    var alertSize: CGSize
    var expandedSize: CGSize

    /// Live shape size, written back by the view on every geometry change
    /// during a morph. The view itself must never read this — observation
    /// would invalidate its body on every animation frame. Only the
    /// controller reads it, for hit rects and pointer tracking.
    var currentSize: CGSize

    /// Controller hook fired with each `currentSize` update, so the
    /// hosting view's hit rect and mouse passthrough track the visual
    /// shape even while the pointer is stationary.
    var onCurrentSizeChange: ((CGSize) -> Void)?

    init(metrics: NotchMetrics) {
        self.metrics = metrics
        self.targetSize = metrics.collapsedSize
        self.peekSize = metrics.peekSize(rows: 0)
        self.alertSize = metrics.alertSize
        self.expandedSize = metrics.expandedSize(tallestColumn: 0, openColumns: 0, emptyColumns: 0)
        self.currentSize = metrics.collapsedSize
    }

    func size(for mode: IslandMode) -> CGSize {
        switch mode {
        case .collapsed:
            return metrics.collapsedSize
        case .hover:
            return metrics.hoverSize
        case .peek:
            return peekSize
        case .alerting:
            return alertSize
        case .expanded:
            return expandedSize
        }
    }
}
