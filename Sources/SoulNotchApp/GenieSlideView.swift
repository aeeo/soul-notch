import AppKit
import QuartzCore

/// genie 的逐行切片几何：纯函数，归一化进度 0（收进锚点小缝）→ 1（完全展开）。
/// 顶部固定，底部向下展开；底边先变宽、顶边滞后，侧边因此呈凹进去的漏斗。
enum GenieGeometry {
    static let rows = 48
    static let slotScale: Double = 0.12
    /// 完全压成一条线的网格会退化，留 2% 高度。
    static let minimumProgress: Double = 0.02

    /// 某一行切片在展开进度 `progress` 时的 frame（view 坐标，左下原点）。
    /// 行号 0 是最上面一行。
    static func sliceFrame(row: Int, rows: Int = GenieGeometry.rows, progress: Double, size: CGSize) -> CGRect {
        let p = min(max(progress, minimumProgress), 1)
        let topFraction = 1 - Double(row) / Double(rows)
        let bottomFraction = 1 - Double(row + 1) / Double(rows)
        let topY = (1 - p * (1 - topFraction)) * Double(size.height)
        let bottomY = (1 - p * (1 - bottomFraction)) * Double(size.height)
        let middle = (topFraction + bottomFraction) / 2
        let spread = p * (1 - middle * (1 - p))
        let width = Double(size.width) * (slotScale + (1 - slotScale) * spread)
        let height = max(0.5, topY - bottomY)
        // 最小高度 0.5 在收起端点会让底边越过画布，往回夹一下。
        let y = max(0, min(bottomY, Double(size.height) - height))
        return CGRect(
            x: (Double(size.width) - width) / 2,
            y: y,
            width: width,
            height: height
        )
    }

    static func easeOutCubic(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return 1 - pow(1 - t, 3)
    }

    static func easeInCubic(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * t
    }
}

/// 把岛的一帧 PNG 切成 48 条横带，每条一个 CALayer；
/// 改 frame 就能得到 genie 的漏斗形变。纯 Core Animation 合成，不叠 Metal 层。
final class GenieSlideView: NSView {
    private var slices: [CALayer] = []
    private let rows: Int

    init?(snapshot: NSImage, size: CGSize, rows: Int = GenieGeometry.rows) {
        guard size.width > 1, size.height > 1,
              let cgImage = snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cgImage.width > 0, cgImage.height > 0
        else { return nil }

        self.rows = rows
        super.init(frame: NSRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        let sliceHeight = CGFloat(cgImage.height) / CGFloat(rows)
        for row in 0..<rows {
            let y = CGFloat(row) * sliceHeight
            let height = min(sliceHeight, CGFloat(cgImage.height) - y)
            let cropped = cgImage.cropping(
                to: CGRect(x: 0, y: y, width: CGFloat(cgImage.width), height: height)
            )
            let slice = CALayer()
            slice.contents = cropped
            slice.contentsGravity = .resize
            slice.magnificationFilter = .linear
            slice.minificationFilter = .linear
            slice.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
            slice.isOpaque = false
            layer?.addSublayer(slice)
            slices.append(slice)
        }
        apply(progress: GenieGeometry.minimumProgress)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// 每行上下各多铺 0.75pt：相邻切片互相压住，避免分数像素在接缝处透出后面的桌面。
    private func displayFrame(row: Int, progress: Double) -> CGRect {
        GenieGeometry.sliceFrame(row: row, rows: rows, progress: progress, size: bounds.size)
            .insetBy(dx: 0, dy: -0.75)
    }

    func apply(progress: Double) {
        // 关掉隐式动画：这里每一帧都由播放器算好，交给 Core Animation 合成。
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (row, slice) in slices.enumerated() {
            slice.frame = displayFrame(row: row, progress: progress)
        }
        CATransaction.commit()
    }

    /// 给 48 条切片一次性装上 GPU 关键帧动画，交给 Core Animation 跟显示器刷新合成。
    /// `completion` 在整段动画结束时回调（也有播放器的兜底计时）。
    func animateGenie(appearing: Bool, duration: TimeInterval, completion: @escaping () -> Void) {
        apply(progress: appearing ? GenieGeometry.minimumProgress : 1)

        let samples = 24
        var framesBySample: [[CGRect]] = []
        var keyTimes: [NSNumber] = []
        for sample in 0...samples {
            let t = Double(sample) / Double(samples)
            let progress = appearing ? GenieGeometry.easeOutCubic(t) : 1 - GenieGeometry.easeInCubic(t)
            framesBySample.append((0..<rows).map {
                displayFrame(row: $0, progress: progress)
            })
            keyTimes.append(NSNumber(value: t))
        }

        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        for (row, slice) in slices.enumerated() {
            let positions = framesBySample.map {
                NSValue(point: CGPoint(x: $0[row].midX, y: $0[row].midY))
            }
            let sizes = framesBySample.map { NSValue(size: $0[row].size) }

            let position = CAKeyframeAnimation(keyPath: "position")
            position.values = positions
            position.keyTimes = keyTimes
            position.duration = duration
            position.timingFunction = CAMediaTimingFunction(name: .linear)
            position.fillMode = .forwards
            position.isRemovedOnCompletion = false
            slice.add(position, forKey: "genie.position")

            let size = CAKeyframeAnimation(keyPath: "bounds.size")
            size.values = sizes
            size.keyTimes = keyTimes
            size.duration = duration
            size.timingFunction = CAMediaTimingFunction(name: .linear)
            size.fillMode = .forwards
            size.isRemovedOnCompletion = false
            slice.add(size, forKey: "genie.size")
        }
        CATransaction.commit()
    }
}

/// genie 播放器：把切片动画交给 Core Animation，自己只负责收尾。
/// 兜底计时防止 CA 完成回调在极端情况下不触发。
final class GeniePlayer {
    private let slideView: GenieSlideView
    private let duration: TimeInterval
    private let appearing: Bool
    private let completion: () -> Void
    private var finished = false
    private var startedAt: CFTimeInterval = 0

    init(
        slideView: GenieSlideView,
        appearing: Bool,
        duration: TimeInterval,
        completion: @escaping () -> Void
    ) {
        self.slideView = slideView
        self.appearing = appearing
        self.duration = duration
        self.completion = completion
    }

    func start() {
        startedAt = CACurrentMediaTime()
        DebugLog.write("genie start appearing=\(appearing) slices=\(GenieGeometry.rows) duration=\(duration)")
        // 强引用自身：动画期间由 CA 完成回调和兜底计时保活。
        slideView.animateGenie(appearing: appearing, duration: duration) { [self] in
            finish()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) { [self] in
            finish()
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        slideView.removeFromSuperview()
        DebugLog.write(
            "genie done appearing=\(appearing) elapsed=\(String(format: "%.3f", CACurrentMediaTime() - startedAt))"
        )
        completion()
    }
}