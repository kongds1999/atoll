import AppKit
import CoreImage
import QuartzCore
import SwiftUI

enum IslandMode: Equatable {
    case collapsed
    case alerting
    case expanded
}

struct IslandView: View {
    @Bindable var store: BoardStore
    @Bindable var session: IslandSession
    var onOpenBoard: () -> Void
    var onSelect: (BoardTask) -> Void

    private var mode: IslandMode { session.layoutMode }
    private var metrics: NotchMetrics { session.metrics }

    var body: some View {
        island
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var island: some View {
        let shapeSize = metrics.contentSize(fromPanel: session.panelSize)
        return ZStack(alignment: .top) {
            chrome(shapeSize: shapeSize)
            content
                .padding(.horizontal, contentHorizontalPadding)
                .padding(.top, contentTopPadding)
                .padding(.bottom, contentBottomPadding)
                .frame(width: shapeSize.width, height: shapeSize.height, alignment: mode == .collapsed ? .center : .top)
                .clipShape(chromeShape)
        }
        .frame(width: shapeSize.width + NotchMetrics.blurPad * 2, height: shapeSize.height + NotchMetrics.blurPad, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: mode)
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .collapsed:
            collapsedBody
        case .alerting:
            alertingBody
        case .expanded:
            expandedBody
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
        case .alerting:
            28
        case .expanded:
            38
        }
    }

    private var contentHorizontalPadding: CGFloat {
        connected ? NotchMetrics.inverseRadius + 16 : 12
    }

    private var contentTopPadding: CGFloat {
        switch mode {
        case .collapsed:
            0
        case .alerting:
            metrics.hasPhysicalNotch ? metrics.notchHeight + 6 : 30
        case .expanded:
            metrics.hasPhysicalNotch ? metrics.notchHeight + 8 : 34
        }
    }

    private var contentBottomPadding: CGFloat {
        mode == .collapsed ? 0 : 14
    }

    private var collapsedBody: some View {
        Group {
            if metrics.hasPhysicalNotch {
                // Keep the icon on the left wing and the title on the right wing.
                // The center gap matches the camera housing, including the padding already applied.
                HStack(spacing: 0) {
                    artwork(featuredTask, size: 16)
                        .frame(width: metrics.collapsedLeftSlot, alignment: .leading)
                    Color.clear
                        .frame(width: metrics.notchWidth)
                    HStack(spacing: 6) {
                        collapsedTitle
                        Spacer(minLength: 4)
                        collapsedCount
                    }
                    .frame(width: metrics.collapsedRightSlot, alignment: .leading)
                }
            } else {
                HStack(spacing: 8) {
                    artwork(featuredTask, size: 16)
                    collapsedTitle
                    Spacer(minLength: 6)
                    collapsedCount
                }
            }
        }
    }

    private var collapsedTitle: some View {
        Text(featuredTask?.title ?? "Atoll")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
    }

    private var collapsedCount: some View {
        Text("\(store.activeCount)")
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.72))
            .monospacedDigit()
    }

    private var alertingBody: some View {
        HStack(spacing: 10) {
            artwork(alertTask, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.highlightedEvent?.message ?? "状态已更新")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(alertTask?.title ?? featuredTask?.title ?? "Atoll")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
    }

    private var expandedBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if let task = featuredTask {
                    onSelect(task)
                } else {
                    onOpenBoard()
                }
            } label: {
                HStack(spacing: 10) {
                    artwork(featuredTask, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(featuredTask?.title ?? "Atoll")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(featuredSubtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.48))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(featuredTask?.status.subtitle ?? "空闲")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 0) {
                stat(store.count(in: .inProgress), "进行中")
                stat(store.count(in: .forReview), "待审阅")
                stat(store.count(in: .queued), "排队")
            }

            VStack(spacing: 6) {
                ForEach(secondaryTasks) { task in
                    Button {
                        onSelect(task)
                    } label: {
                        HStack(spacing: 8) {
                            artwork(task, size: 16)
                            Text(task.displayNumber)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.5))
                                .monospacedDigit()
                            Text(task.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            Text(task.status.subtitle)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Button(action: onOpenBoard) {
                Text("打开看板")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.12), in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
    }

    private func stat(_ value: Int, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func artwork(_ task: BoardTask?, size: CGFloat) -> some View {
        AgentIconView(source: task?.session?.source ?? .custom, size: size)
    }

    private var featuredTask: BoardTask? {
        store.tasks(in: .forReview).first
            ?? store.tasks(in: .inProgress).first
            ?? store.tasks.sorted { $0.updatedAt > $1.updatedAt }.first
    }

    private var secondaryTasks: [BoardTask] {
        let featuredID = featuredTask?.id
        let ordered = store.tasks(in: .forReview) + store.tasks(in: .inProgress) + store.tasks(in: .queued)
        return Array(ordered.filter { $0.id != featuredID }.prefix(2))
    }

    private var featuredSubtitle: String {
        if let task = featuredTask {
            if !task.progress.isEmpty { return task.progress }
            if let session = task.session { return session.source.title }
            return task.displayNumber
        }
        return "还没有任务"
    }

    private var alertTask: BoardTask? {
        if let event = store.highlightedEvent,
           let task = store.tasks.first(where: { $0.number == event.taskNumber }) {
            return task
        }
        return featuredTask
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

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(mode: IslandMode, metrics: NotchMetrics, panelSize: CGSize) {
        let connected = mode != .collapsed
        inverseRadius = connected ? NotchMetrics.inverseRadius : 0
        topRadius = connected ? 0 : metrics.collapsedSize.height / 2
        switch mode {
        case .collapsed:
            bottomRadius = metrics.collapsedSize.height / 2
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
        backdrop?.frame = bounds
        maskLayer.frame = bounds
        refreshMask()
    }

    func refreshMask() {
        guard bounds.width > 1, bounds.height > 1, shapeSize.width > 1, shapeSize.height > 1 else { return }
        guard let backdrop, let mask = makeOuterMask() else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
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
