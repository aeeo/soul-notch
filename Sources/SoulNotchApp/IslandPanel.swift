import AppKit
import SoulNotchCore

/// 灵动岛窗口：贴住屏幕顶端正中，无边框、始终不成为 key、不抢前台 App。
final class IslandPanel: NSPanel {
    // 始终不成为 key：悬停打开绝不抢用户正在打字的键盘焦点；Esc 由全局监听兜底。
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 面板始终不成为 key；每次左键由控制器在这里直接命中图标条目，
    /// 不依赖 AppKit 的 acceptsFirstMouse 链路，也不会抢键盘焦点。
    var onFirstMouseDown: ((NSPoint) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow, let handler = onFirstMouseDown,
           handler(event.locationInWindow) {
            return
        }
        super.sendEvent(event)
    }

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .none
    }
}

/// 深色岛底：刘海下方的一块浮动圆角小窗，顶上带一个指向刘海的小尖。
/// 用纯色 + `CAShapeLayer` 遮罩（不是 NSVisualEffectView 模糊），
/// 这样 genie 截图与真实岛的颜色完全一致，切换时不会闪。
final class IslandBackground: NSView {
    private let cornerRadius: CGFloat = 16
    private let tailWidth: CGFloat = 24
    private let shapeMask = CAShapeLayer()
    private let border = CAShapeLayer()
    private var lastPathSize = NSSize.zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor(calibratedWhite: 0.075, alpha: 0.97).cgColor

        shapeMask.fillColor = NSColor.black.cgColor
        layer?.mask = shapeMask

        border.fillColor = NSColor.clear.cgColor
        border.strokeColor = NSColor.white.withAlphaComponent(0.08).cgColor
        border.lineWidth = 1
        border.lineJoin = .round
        layer?.addSublayer(border)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        let size = bounds.size
        guard size.width > 1, size.height > 1, size != lastPathSize else { return }
        lastPathSize = size

        let path = Self.bubblePath(in: bounds, cornerRadius: cornerRadius, tailWidth: tailWidth)
        shapeMask.frame = bounds
        shapeMask.path = path.cgPath
        border.frame = bounds
        border.path = path.cgPath
    }

    /// 一体成型的仪表气泡：圆角矩形 → 直线小尖 → 继续圆角矩形，一条闭合路径。
    static func bubblePath(in rect: NSRect, cornerRadius: CGFloat, tailWidth: CGFloat) -> NSBezierPath {
        let tail = min(IslandLayout.tailHeight, rect.height / 3)
        let radius = min(cornerRadius, min(rect.width / 2, (rect.height - tail) / 2))
        let bodyTop = rect.maxY - tail
        let half = min(tailWidth, rect.width - radius * 2) / 2

        let path = NSBezierPath()
        // 底边 + 右下角
        path.move(to: NSPoint(x: rect.minX + radius, y: rect.minY))
        path.line(to: NSPoint(x: rect.maxX - radius, y: rect.minY))
        path.appendArc(
            withCenter: NSPoint(x: rect.maxX - radius, y: rect.minY + radius),
            radius: radius,
            startAngle: -90,
            endAngle: 0
        )
        // 右边 + 右上角
        path.line(to: NSPoint(x: rect.maxX, y: bodyTop - radius))
        path.appendArc(
            withCenter: NSPoint(x: rect.maxX - radius, y: bodyTop - radius),
            radius: radius,
            startAngle: 0,
            endAngle: 90
        )
        // 顶边到小尖右肩，直线收进尖端，再直线放回左肩。
        path.line(to: NSPoint(x: rect.midX + half, y: bodyTop))
        path.line(to: NSPoint(x: rect.midX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.midX - half, y: bodyTop))
        // 顶边回左上角
        path.line(to: NSPoint(x: rect.minX + radius, y: bodyTop))
        path.appendArc(
            withCenter: NSPoint(x: rect.minX + radius, y: bodyTop - radius),
            radius: radius,
            startAngle: 90,
            endAngle: 180
        )
        // 左边 + 左下角
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + radius))
        path.appendArc(
            withCenter: NSPoint(x: rect.minX + radius, y: rect.minY + radius),
            radius: radius,
            startAngle: 180,
            endAngle: 270
        )
        path.close()
        return path
    }
}

/// 图标解析：系统项用符号，第三方项用 App 图标。
enum ItemIcon {
    static func image(for item: MenuBarItem) -> NSImage {
        if let symbol = item.symbol,
           let image = NSImage(systemSymbolName: symbol, accessibilityDescription: item.displayName) {
            return image
        }
        if let app = NSRunningApplication(processIdentifier: item.raw.pid), let icon = app.icon {
            return icon
        }
        if let bundleID = item.raw.bundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }
}

/// 一行里的一项：图标在上、名称在下，整块可点（像 Dock 的一格）。
final class ItemChipView: NSView {
    private let iconView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var tracking: NSTrackingArea?

    var onOpen: (() -> Void)?

    init(title: String, image: NSImage, tint: NSColor = .labelColor, help: String = "打开它的菜单") {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 8

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = image
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.contentTintColor = tint

        label.translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = title
        label.font = .systemFont(ofSize: 10.5, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // 图标 + 名称作为一组垂直居中，不靠写死 top/bottom 留白。
        let content = NSStackView(views: [iconView, label])
        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = 3
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)

        let maxLabelWidth = label.widthAnchor.constraint(lessThanOrEqualToConstant: 104)
        maxLabelWidth.priority = .defaultHigh

        let contentWidth = content.widthAnchor.constraint(equalTo: widthAnchor, constant: -4)
        contentWidth.priority = .init(999)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 52),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 44),

            content.centerXAnchor.constraint(equalTo: centerXAnchor),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            content.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 2),
            content.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            contentWidth,

            iconView.widthAnchor.constraint(equalToConstant: 20),
            iconView.heightAnchor.constraint(equalToConstant: 20),
            maxLabelWidth,
        ])

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        setAccessibilityHelp(help)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
