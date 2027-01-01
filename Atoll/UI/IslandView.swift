import AppKit
import CoreImage
import QuartzCore
import SwiftUI

enum IslandMode: Equatable, Hashable {
    case collapsed
    case peek
    case alerting
    case expanded
}

struct IslandView: View {
    @Bindable var store: BoardStore
    @Bindable var presentation: IslandPresentation
    var onOpenBoard: () -> Void
    var onSelect: (BoardTask) -> Void
    var onExpand: () -> Void = {}
    var onCollapseToPeek: () -> Void = {}

    private var mode: IslandMode { presentation.layoutMode }
    private var metrics: NotchMetrics { presentation.metrics }

    var body: some View {
        let shapeSize = liveShapeSize
        ZStack(alignment: .top) {
            chrome(shapeSize: shapeSize)
            islandContent(shapeSize: shapeSize)
                .frame(width: shapeSize.width, height: shapeSize.height, alignment: .top)
                .clipShape(chromeShape)
        }
        .frame(
            width: shapeSize.width + NotchMetrics.blurPad * 2,
            height: shapeSize.height + NotchMetrics.blurPad,
            alignment: .top
        )
        .animation(.easeOut(duration: 0.18), value: store.highlightedEvent?.id)
    }

    private var liveShapeSize: CGSize {
        let size = presentation.panelSize
        if size.width > 1, size.height > 1 { return size }
        return metrics.collapsedSize
    }

    @ViewBuilder
    private func islandContent(shapeSize: CGSize) -> some View {
        ZStack(alignment: .top) {
            if presentation.compactReveal > 0.01 {
                collapsedBody
                    .frame(width: metrics.collapsedSize.width, height: metrics.collapsedSize.height)
                    .opacity(presentation.compactReveal)
            }
            if mode != .collapsed, presentation.contentReveal > 0.01 {
                // The chrome morphs; the content only cross-fades with a
                // slight rise and a barely-there settle scale, so text
                // never shrinks the way a fit-to-shape scale would.
                openIsland
                    .frame(
                        width: max(presentation.layoutSize.width, 1),
                        height: max(presentation.layoutSize.height, 1),
                        alignment: .top
                    )
                    .scaleEffect(0.985 + 0.015 * presentation.contentReveal, anchor: .top)
                    .offset(y: (1 - presentation.contentReveal) * 6)
                    .frame(width: shapeSize.width, height: shapeSize.height, alignment: .top)
                    .opacity(presentation.contentReveal)
            }
        }
    }

    private func chrome(shapeSize: CGSize) -> some View {
        chromeShape
            .fill(Color.black)
            .frame(width: shapeSize.width, height: shapeSize.height)
            .allowsHitTesting(false)
    }

    private var chromeShape: IslandChromeShape {
        IslandChromeShape(
            inverseRadius: connected ? NotchMetrics.inverseRadius : 0,
            bottomRadius: bottomRadius,
            topRadius: topRadius
        )
    }

    private var connected: Bool { mode != .collapsed }

    private var topRadius: CGFloat {
        connected ? 0 : metrics.collapsedSize.height / 2
    }

    private var bottomRadius: CGFloat {
        switch mode {
        case .collapsed:
            metrics.collapsedSize.height / 2
        case .peek:
            32
        case .alerting:
            28
        case .expanded:
            38
        }
    }

    private var collapsedBody: some View {
        Group {
            if metrics.hasPhysicalNotch {
                // Keep the status mark on the left wing and the title on the right wing.
                // The center gap matches the camera housing.
                HStack(spacing: 0) {
                    statusDot
                        .frame(width: metrics.collapsedLeftSlot, alignment: .leading)
                    Color.clear
                        .frame(width: metrics.notchWidth)
                    HStack(spacing: 6) {
                        Text(collapsedTitle)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(store.activeCount)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                            .monospacedDigit()
                    }
                    .frame(width: metrics.collapsedRightSlot, alignment: .leading)
                }
                .padding(.horizontal, 12)
            } else {
                HStack(spacing: 8) {
                    statusDot
                    Text(collapsedTitle)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                    Spacer(minLength: 6)
                    Text("\(store.activeCount)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                        .monospacedDigit()
                }
                .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var openIsland: some View {
        ZStack(alignment: .topLeading) {
            if mode == .peek {
                // Whole-peek click target behind the content: rows and
                // buttons sit above it and keep their own actions.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { onExpand() }
            }
            VStack(alignment: .leading, spacing: mode == .alerting ? 8 : 10) {
                header
                if mode == .peek {
                    peekBody
                }
                if mode == .alerting {
                    alertBody
                }
                if mode == .expanded {
                    expandedBody
                }
            }
        }
        .padding(.horizontal, NotchMetrics.inverseRadius + (mode == .expanded ? 12 : 14))
        .padding(.top, metrics.hasPhysicalNotch ? metrics.notchHeight + 6 : 12)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 8) {
            statusDot
            Text("Atoll")
                .font(.system(size: mode == .expanded ? 13 : 12, weight: .semibold))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text(mode == .alerting ? collapsedTitle : glanceSummary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
            if mode == .expanded {
                Button(action: onCollapseToPeek) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .help("收起为一览")
            }
            if mode == .peek || mode == .expanded {
                Button(action: onOpenBoard) {
                    Text("打开看板")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
    }

    /// Alcove-style glance: a few priority rows under the notch, nothing
    /// more. Tapping the empty area (or scrolling down) opens the board;
    /// rows and buttons keep their own actions.
    private var peekBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if priorityTasks.isEmpty {
                Text("还没有任务")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                ForEach(priorityTasks) { task in
                    Button {
                        onSelect(task)
                    } label: {
                        PeekTaskRow(task: task)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                Text("点击展开看板 · 向下滑动展开")
                Spacer(minLength: 8)
                Text("\(store.tasks.count) 个任务")
                    .monospacedDigit()
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.42))
            .padding(.horizontal, 2)
            .frame(minHeight: 16)
        }
    }

    /// Review first, then running, then queued — the tasks a glance at the
    /// notch should surface. Mirrors the row cap in NotchMetrics.peekSize.
    private var priorityTasks: [BoardTask] {
        let ordered = [TaskStatus.forReview, .inProgress, .queued]
            .flatMap { store.tasks(in: $0) }
        return Array(ordered.prefix(3))
    }

    private var alertBody: some View {
        HStack(alignment: .top, spacing: 10) {
            if let task = highlightedTask, let session = task.session {
                AgentIconView(source: session.source, size: 22)
            } else {
                statusDot
                    .padding(.top, 6)
            }
            VStack(alignment: .leading, spacing: 3) {
                if let event = store.highlightedEvent {
                    Text(event.announcementHeadline(for: highlightedTask))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                if let task = highlightedTask {
                    if !task.progress.isEmpty {
                        Text(task.progress)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        StatusDot(status: task.status)
                        Text(task.status.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        if let session = task.session {
                            Text("·")
                                .foregroundStyle(.white.opacity(0.3))
                            Text(session.source.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var statusDot: some View {
        Circle()
            .fill(store.count(in: .inProgress) > 0 ? Color.blue : Color.white.opacity(0.35))
            .frame(width: 7, height: 7)
    }

    private var expandedBody: some View {
        let columns = islandColumns
        return Group {
            if store.tasks.isEmpty {
                Text("还没有任务")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(columns.open) { status in
                        IslandColumnView(
                            status: status,
                            tasks: store.tasks(in: status),
                            onSelect: onSelect
                        )
                    }
                    if !columns.empty.isEmpty {
                        IslandEmptyColumnStack(statuses: columns.empty)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var islandColumns: (open: [TaskStatus], empty: [TaskStatus]) {
        BoardColumns.islandSplit(count: store.count(in:))
    }

    private var highlightedTask: BoardTask? {
        guard let event = store.highlightedEvent else { return nil }
        return store.tasks.first { $0.id == event.taskID }
    }

    private var collapsedTitle: String {
        if store.count(in: .forReview) > 0 {
            return "\(store.count(in: .forReview)) 待审阅"
        }
        if store.count(in: .inProgress) > 0 {
            return "\(store.count(in: .inProgress)) 进行中"
        }
        return "Atoll"
    }

    private var glanceSummary: String {
        var parts: [String] = []
        if store.count(in: .inProgress) > 0 {
            parts.append("\(store.count(in: .inProgress)) 进行中")
        }
        if store.count(in: .forReview) > 0 {
            parts.append("\(store.count(in: .forReview)) 待审阅")
        }
        if store.count(in: .queued) > 0 {
            parts.append("\(store.count(in: .queued)) 排队")
        }
        if parts.isEmpty {
            return "\(store.tasks.count) 个任务"
        }
        return parts.joined(separator: " · ")
    }
}

private struct PeekTaskRow: View {
    var task: BoardTask

    var body: some View {
        HStack(spacing: 8) {
            StatusDot(status: task.status)
            Text(task.displayNumber)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
                .monospacedDigit()
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let session = task.session {
                AgentIconView(source: session.source, size: 15)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
    }

    private var subtitle: String {
        if !task.progress.isEmpty { return task.progress }
        if let session = task.session { return session.source.title }
        return task.status.title
    }
}

private struct IslandColumnView: View {
    var status: TaskStatus
    var tasks: [BoardTask]
    var onSelect: (BoardTask) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                StatusDot(status: status)
                Text(status.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(tasks.count)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .monospacedDigit()
            }
            .padding(.horizontal, 2)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(tasks) { task in
                        Button {
                            onSelect(task)
                        } label: {
                            IslandTaskCard(task: task)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.automatic)
            .atollOverlayScrollers()
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct IslandEmptyColumnStack: View {
    var statuses: [TaskStatus]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(statuses) { status in
                HStack(spacing: 6) {
                    StatusDot(status: status)
                    Text(status.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 6)
                    Text("0")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.4))
                        .monospacedDigit()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .frame(width: 124, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(width: 124, alignment: .top)
    }
}

private struct IslandTaskCard: View {
    var task: BoardTask

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(task.displayNumber)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .monospacedDigit()
                Spacer(minLength: 4)
                StatusDot(status: task.status)
            }
            Text(task.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !task.progress.isEmpty {
                Text(task.progress)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            if let session = task.session {
                HStack(spacing: 5) {
                    AgentIconView(source: session.source, size: 13)
                    Text(session.source.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AtollTheme.color(for: task.status))
                        .lineLimit(1)
                }
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
    }
}

/// Progressive backdrop blur around the island rim. The island body stays opaque and sharp.
final class IslandOuterBlurView: NSView {
    var inverseRadius: CGFloat = 0
    var bottomRadius: CGFloat = 0
    var topRadius: CGFloat = 0
    var shapeSize: CGSize = .zero
    var feather: CGFloat = 26
    var blurRadius: CGFloat = 34

    private var backdrop: CALayer?
    private let maskLayer = CALayer()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    // The halo mask is the expensive part (full-size CoreImage blur plus a
    // per-pixel pass). Cache it per mode and 24pt size bucket; animation
    // frames inside a bucket reuse the image and let contentsGravity
    // stretch it, so a morph recomputes a handful of masks, not one per
    // display frame.
    private struct MaskCacheKey: Hashable {
        var mode: IslandMode
        var boundsWidthBucket: Int
        var boundsHeightBucket: Int
        var shapeWidthBucket: Int
        var shapeHeightBucket: Int
        var bottomRadius: Int
        var topRadius: Int
        var scale: Int
    }

    private var currentMode: IslandMode = .collapsed
    private var maskCache: [MaskCacheKey: CGImage] = [:]
    private var appliedKey: MaskCacheKey?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(mode: IslandMode, metrics: NotchMetrics, panelSize: CGSize) {
        currentMode = mode
        let connected = mode != .collapsed
        inverseRadius = connected ? NotchMetrics.inverseRadius : 0
        topRadius = connected ? 0 : metrics.collapsedSize.height / 2
        switch mode {
        case .collapsed:
            bottomRadius = metrics.collapsedSize.height / 2
            feather = 26
            blurRadius = 34
        case .peek:
            bottomRadius = 32
            feather = 26
            blurRadius = 34
        case .alerting:
            bottomRadius = 28
            feather = 24
            blurRadius = 32
        case .expanded:
            bottomRadius = 38
            feather = 28
            blurRadius = 36
        }
        shapeSize = metrics.contentSize(fromPanel: panelSize)
        refreshMask()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    func configure() {
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor
        maskLayer.contentsGravity = .resize
        guard backdrop == nil, let backdropClass = NSClassFromString("CABackdropLayer") as? NSObject.Type else { return }
        let layer = backdropClass.init() as! CALayer
        layer.setValue(true, forKey: "windowServerAware")
        layer.masksToBounds = false
        self.layer?.addSublayer(layer)
        backdrop = layer
    }

    override func layout() {
        super.layout()
        // Frames only. The mask image stretches with the panel; recomputing
        // it here would put the blur back on the per-frame path.
        backdrop?.frame = bounds
        maskLayer.frame = bounds
        if appliedKey == nil {
            refreshMask()
        }
    }

    func refreshMask() {
        guard bounds.width > 1, bounds.height > 1, shapeSize.width > 1, shapeSize.height > 1 else { return }
        guard let backdrop else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let key = MaskCacheKey(
            mode: currentMode,
            boundsWidthBucket: Self.bucket(bounds.width),
            boundsHeightBucket: Self.bucket(bounds.height),
            shapeWidthBucket: Self.bucket(shapeSize.width),
            shapeHeightBucket: Self.bucket(shapeSize.height),
            bottomRadius: Int(bottomRadius.rounded()),
            topRadius: Int(topRadius.rounded()),
            scale: Int((scale * 100).rounded())
        )
        if key == appliedKey, maskLayer.contents != nil {
            backdrop.frame = bounds
            maskLayer.frame = bounds
            return
        }
        let mask: CGImage
        if let cached = maskCache[key] {
            mask = cached
        } else {
            guard let made = makeOuterMask() else { return }
            if maskCache.count >= 24 {
                maskCache.removeAll()
            }
            maskCache[key] = made
            mask = made
        }
        appliedKey = key
        backdrop.contentsScale = scale
        maskLayer.contentsScale = scale
        maskLayer.frame = bounds
        maskLayer.contents = mask

        // Uniform backdrop blur, faded by the outer halo mask. The island body is punched out
        // of the mask and covered by an opaque black fill, so only the surrounding desktop blurs.
        if let filter = Self.makeFilter("gaussianBlur") {
            filter.setValue(blurRadius, forKey: "inputRadius")
            backdrop.filters = [filter]
            backdrop.mask = maskLayer
        } else if let filter = Self.makeFilter("variableBlur") {
            filter.setValue(blurRadius, forKey: "inputRadius")
            filter.setValue(mask, forKey: "inputMaskImage")
            filter.setValue(true, forKey: "inputNormalizeEdges")
            backdrop.filters = [filter]
            backdrop.mask = nil
        }
    }

    private static func bucket(_ value: CGFloat) -> Int {
        Int((value / 24).rounded())
    }

    private func makeOuterMask() -> CGImage? {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let pixelWidth = max(Int((bounds.width * scale).rounded()), 1)
        let pixelHeight = max(Int((bounds.height * scale).rounded()), 1)
        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // AppKit / CALayer masks use a bottom-left origin. Keep the island pinned to the top edge.
        context.scaleBy(x: scale, y: scale)
        context.clear(CGRect(origin: .zero, size: bounds.size))

        let pad = NotchMetrics.blurPad
        let islandRect = CGRect(
            x: pad,
            y: bounds.height - shapeSize.height,
            width: shapeSize.width,
            height: shapeSize.height
        )
        guard let path = islandPath(in: islandRect) else { return nil }

        context.setFillColor(NSColor.white.cgColor)
        context.addPath(path)
        context.fillPath()

        guard let filled = context.makeImage() else { return nil }
        let blurred = CIImage(cgImage: filled)
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: feather * scale])
            .cropped(to: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        guard let blurredImage = ciContext.createCGImage(blurred, from: blurred.extent) else { return nil }

        guard let punch = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        punch.draw(blurredImage, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        punch.scaleBy(x: scale, y: scale)
        // Punch the island body out so the halo only remains outside the opaque black fill.
        punch.setBlendMode(.destinationOut)
        punch.setFillColor(NSColor.white.cgColor)
        punch.addPath(path)
        punch.fillPath()
        guard let punched = punch.makeImage() else { return nil }
        return strengthenHalo(punched)
    }

    /// Gaussian feathering leaves the rim too faint. Lift mid-alpha so the outer ring
    /// stays visibly blurred while the far edge still falls off into the desktop.
    private func strengthenHalo(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height)
        for y in 0..<height {
            for x in 0..<width {
                let index = y * context.bytesPerRow + x * 4
                let alpha = bytes[index + 3]
                guard alpha > 0 else { continue }
                let lifted = pow(Double(alpha) / 255.0, 0.42)
                let boosted = UInt8(min(255, Int((lifted * 255.0).rounded())))
                bytes[index] = boosted
                bytes[index + 1] = boosted
                bytes[index + 2] = boosted
                bytes[index + 3] = boosted
            }
        }
        return context.makeImage()
    }

    private func islandPath(in rect: CGRect) -> CGPath? {
        let swiftUIRect = CGRect(x: rect.minX, y: 0, width: rect.width, height: rect.height)
        let path = IslandChromeShape(
            inverseRadius: inverseRadius,
            bottomRadius: bottomRadius,
            topRadius: topRadius
        ).path(in: swiftUIRect).cgPath
        var transform = CGAffineTransform(translationX: 0, y: rect.maxY)
        transform = transform.scaledBy(x: 1, y: -1)
        return path.copy(using: &transform)
    }

    private static func makeFilter(_ type: String) -> NSObject? {
        guard let filterClass = NSClassFromString("CAFilter") else { return nil }
        let selector = NSSelectorFromString("filterWithType:")
        guard let method = class_getClassMethod(filterClass, selector) else { return nil }
        typealias FilterFn = @convention(c) (AnyClass, Selector, NSString) -> AnyObject?
        let function = unsafeBitCast(method_getImplementation(method), to: FilterFn.self)
        return function(filterClass, selector, type as NSString) as? NSObject
    }
}

struct IslandChromeShape: Shape {
    var inverseRadius: CGFloat
    var bottomRadius: CGFloat
    var topRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(inverseRadius, AnimatablePair(bottomRadius, topRadius)) }
        set {
            inverseRadius = newValue.first
            bottomRadius = newValue.second.first
            topRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let inverse = min(max(inverseRadius, 0), rect.width / 4, rect.height / 3)
        if inverse < 0.5 {
            let radius = min(max(topRadius, bottomRadius), rect.height / 2, rect.width / 2)
            return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
        }

        let bottom = min(max(bottomRadius, 0), (rect.width - inverse * 2) / 2, rect.height - inverse)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.minX + inverse, y: rect.minY + inverse),
            control1: CGPoint(x: rect.minX + inverse * 0.55, y: rect.minY),
            control2: CGPoint(x: rect.minX + inverse, y: rect.minY + inverse * 0.45)
        )
        path.addLine(to: CGPoint(x: rect.minX + inverse, y: rect.maxY - bottom))
        path.addCurve(
            to: CGPoint(x: rect.minX + inverse + bottom, y: rect.maxY),
            control1: CGPoint(x: rect.minX + inverse, y: rect.maxY - bottom * 0.45),
            control2: CGPoint(x: rect.minX + inverse + bottom * 0.45, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - inverse - bottom, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.maxX - inverse, y: rect.maxY - bottom),
            control1: CGPoint(x: rect.maxX - inverse - bottom * 0.45, y: rect.maxY),
            control2: CGPoint(x: rect.maxX - inverse, y: rect.maxY - bottom * 0.45)
        )
        path.addLine(to: CGPoint(x: rect.maxX - inverse, y: rect.minY + inverse))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.maxX - inverse, y: rect.minY + inverse * 0.45),
            control2: CGPoint(x: rect.maxX - inverse * 0.55, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}
