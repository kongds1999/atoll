import Foundation
import Observation

@MainActor
@Observable
final class IslandPresentation {
    var mode: IslandMode = .collapsed
    var retainedMode: IslandMode = .peek
    var panelSize: CGSize = .zero
    var targetSize: CGSize = .zero
    var retainedSize: CGSize = .zero
    var metrics: NotchMetrics

    init(metrics: NotchMetrics) {
        self.metrics = metrics
        self.panelSize = metrics.collapsedSize
        self.targetSize = metrics.collapsedSize
        self.retainedSize = metrics.collapsedSize
    }

    /// Keep the open layout until the panel is almost a pill, so the compact
    /// title never sits on top of a still-visible task list.
    var layoutMode: IslandMode {
        if mode != .collapsed { return mode }
        if morphProgress > 0.04 {
            return retainedMode == .collapsed ? .peek : retainedMode
        }
        return .collapsed
    }

    var layoutSize: CGSize {
        switch layoutMode {
        case .collapsed:
            return metrics.collapsedSize
        case .peek, .alerting, .expanded:
            if retainedSize.width > 1, retainedSize.height > 1 {
                return retainedSize
            }
            return targetSize
        }
    }

    var morphProgress: CGFloat {
        let collapsed = metrics.collapsedSize
        let open = openSize
        let widthSpan = max(open.width - collapsed.width, 1)
        let heightSpan = max(open.height - collapsed.height, 1)
        let widthProgress = (panelSize.width - collapsed.width) / widthSpan
        let heightProgress = (panelSize.height - collapsed.height) / heightSpan
        return min(1, max(0, min(widthProgress, heightProgress)))
    }

    /// Open content fades in early as the shape leaves the pill. The island
    /// body does the morphing; text itself is never scaled down to fit.
    var contentReveal: CGFloat {
        Self.smoothstep(0.04, 0.22, morphProgress)
    }

    /// Compact title yields to the open layout almost immediately, and comes
    /// back only once the island is nearly a pill again on the way down.
    var compactReveal: CGFloat {
        1 - Self.smoothstep(0.06, 0.20, morphProgress)
    }

    var cornerRadius: CGFloat {
        let collapsed: CGFloat = metrics.hasPhysicalNotch ? 12 : 16
        let expanded = AtollTheme.islandRadius
        return collapsed + (expanded - collapsed) * morphProgress
    }

    var shadowRadius: CGFloat {
        10 + 8 * morphProgress
    }

    var shadowY: CGFloat {
        4 + 6 * morphProgress
    }

    private var openSize: CGSize {
        let source = mode != .collapsed ? targetSize : retainedSize
        return CGSize(
            width: max(source.width, metrics.collapsedSize.width),
            height: max(source.height, metrics.collapsedSize.height)
        )
    }

    private static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, (x - edge0) / max(edge1 - edge0, 0.0001)))
        return t * t * (3 - 2 * t)
    }
}
