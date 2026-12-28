import Foundation
import Observation

@MainActor
@Observable
final class IslandPresentation {
    var mode: IslandMode = .collapsed
    var retainedMode: IslandMode = .expanded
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
            return retainedMode == .collapsed ? .expanded : retainedMode
        }
        return .collapsed
    }

    var layoutSize: CGSize {
        switch layoutMode {
        case .collapsed:
            return metrics.collapsedSize
        case .alerting, .expanded:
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

    /// Open content scales with the island, so it can fade in as soon as the
    /// shape leaves the pill instead of waiting and leaving an empty body.
    var contentReveal: CGFloat {
        Self.smoothstep(0.08, 0.30, morphProgress)
    }

    /// Compact title stays on the pill while the island is still small, then
    /// yields to the open layout. The reverse happens on collapse.
    var compactReveal: CGFloat {
        1 - Self.smoothstep(0.12, 0.28, morphProgress)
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
