import AppKit
import CoreGraphics

/// 一个显示器的菜单栏几何，表达式为 AppKit 全局坐标（左下原点）。
public struct ScreenGeometry: Codable, Equatable, Sendable {
    public let displayID: UInt32
    public let name: String
    public let frame: CGRect
    /// 这个显示器菜单栏的高度（点）。
    public let menuBarHeight: CGFloat
    /// 刘海在 AppKit 坐标里的矩形；没有刘海时为 nil。
    public let notch: CGRect?

    public var hasNotch: Bool { notch != nil }

    /// 菜单栏占据的那条横带。
    public var menuBarBand: CGRect {
        CGRect(
            x: frame.minX,
            y: frame.maxY - menuBarHeight,
            width: frame.width,
            height: menuBarHeight
        )
    }

    public init(
        displayID: UInt32,
        name: String,
        frame: CGRect,
        menuBarHeight: CGFloat,
        notch: CGRect?
    ) {
        self.displayID = displayID
        self.name = name
        self.frame = frame
        self.menuBarHeight = menuBarHeight
        self.notch = notch
    }

    /// 本机当前所有显示器。
    public static func current() -> [ScreenGeometry] {
        NSScreen.screens.map { screen in
            let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
                .uint32Value ?? 0
            let computed = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
            // 菜单栏高度优先用可视线与全屏线的差；副屏可能报 0，
            // 再退回安全区与系统默认值。
            let fallback = screen.safeAreaInsets.top > 0
                ? screen.safeAreaInsets.top
                : NSStatusBar.system.thickness
            return ScreenGeometry(
                displayID: displayID,
                name: screen.localizedName,
                frame: screen.frame,
                menuBarHeight: computed > 0 ? computed : fallback,
                notch: notchRect(for: screen)
            )
        }
    }

    /// 从两个辅助区推出刘海矩形。纯函数，方便用固定数据单测。
    ///
    /// 刘海宽度 = 全宽 - 左辅助区 - 右辅助区；没有辅助区或宽度不足时返回 nil。
    public static func notchRect(
        frame: CGRect,
        auxiliaryTopLeftWidth: CGFloat?,
        auxiliaryTopRightWidth: CGFloat?,
        safeAreaTop: CGFloat
    ) -> CGRect? {
        guard safeAreaTop > 0,
              let left = auxiliaryTopLeftWidth,
              let right = auxiliaryTopRightWidth
        else { return nil }
        let width = frame.width - left - right
        guard width > 1 else { return nil }
        return CGRect(
            x: frame.minX + left,
            y: frame.maxY - safeAreaTop,
            width: width,
            height: safeAreaTop
        )
    }

    /// 本机某个 NSScreen 的刘海矩形。
    public static func notchRect(for screen: NSScreen) -> CGRect? {
        guard
            screen.safeAreaInsets.top > 0,
            let left = screen.auxiliaryTopLeftArea,
            let right = screen.auxiliaryTopRightArea
        else { return nil }
        let width = screen.frame.width - left.width - right.width
        guard width > 1 else { return nil }
        let height = screen.safeAreaInsets.top
        return CGRect(
            x: left.maxX,
            y: screen.frame.maxY - height,
            width: width,
            height: height
        )
    }
}

/// 在 AppKit 的左下原点空间和辅助功能的左上原点空间之间换算。
/// 全仓只有这里做 y 翻转，调用点不得手写。
public struct AXSpace: Codable, Equatable, Sendable {
    public let primaryHeight: CGFloat

    public init(primaryHeight: CGFloat) {
        self.primaryHeight = primaryHeight
    }

    public static func current() -> AXSpace {
        let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero })
            ?? NSScreen.screens.first
        return AXSpace(primaryHeight: primary?.frame.height ?? 0)
    }

    public func axRect(fromNS rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX,
            y: primaryHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    public func nsRect(fromAX rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX,
            y: primaryHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// 某个显示器菜单栏带在辅助功能坐标里的位置。
    public func menuBarBandAX(for screen: ScreenGeometry) -> CGRect {
        axRect(fromNS: screen.menuBarBand)
    }

    /// 某个显示器刘海在辅助功能坐标里的位置。
    public func notchAX(for screen: ScreenGeometry) -> CGRect? {
        screen.notch.map { axRect(fromNS: $0) }
    }
}