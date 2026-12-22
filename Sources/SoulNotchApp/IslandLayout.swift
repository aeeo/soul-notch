import AppKit
import SoulNotchCore

/// 岛的几何：挂在刘海**下缘**的浮动小窗，顶上留一个指向刘海的小尖。
/// 纯计算，不读偏好单例、不碰窗口服务，方便用固定屏幕数据单测。
enum IslandLayout {
    /// 小尖高度：窗口最上面这一段是透明三角，指向刘海。
    static let tailHeight: CGFloat = 8
    /// 小尖顶点与刘海下缘的间隙，让尖尖「指着」而不是贴死。
    static let tailGap: CGFloat = 2
    static let contentGap: CGFloat = 8
    static let rowHeight: CGFloat = 52
    static let minWidth: CGFloat = 240
    static let screenMargin: CGFloat = 4

    /// 小尖顶点：刘海下缘往下留 `tailGap`；没有刘海就挂在菜单栏下缘。
    static func anchorTop(on screen: ScreenGeometry) -> CGFloat {
        (screen.notch?.minY ?? screen.menuBarBand.minY) - tailGap
    }

    /// 内容行距窗口顶边的距离：让小尖不压到图标。
    static var contentTop: CGFloat { tailHeight + contentGap }

    /// 展开态：顶边固定在锚点，向下长出小尖 + 一行图标 + 上下留白。
    static func expandedFrame(
        on screen: ScreenGeometry,
        contentWidth: CGFloat,
        maxWidthRatio: Double
    ) -> NSRect {
        // 0% 是合法设置，但岛仍要留下可点的一行：上限再低也不低于最小可用宽度。
        let rawMax = min(screen.frame.width * CGFloat(maxWidthRatio), screen.frame.width - 16)
        let maxWidth = max(rawMax, minWidth)
        let width = min(max(contentWidth + 28, minWidth), maxWidth)
        let height = tailHeight + contentGap + rowHeight + contentGap
        let x = clampX(anchorX(on: screen), width: width, screen: screen)
        return NSRect(
            x: x,
            y: anchorTop(on: screen) - height,
            width: width,
            height: height
        )
    }

    /// 岛在横向上对准刘海中心；没有刘海就对屏幕中心。
    private static func anchorX(on screen: ScreenGeometry) -> CGFloat {
        screen.notch?.midX ?? screen.frame.midX
    }

    private static func clampX(_ centerX: CGFloat, width: CGFloat, screen: ScreenGeometry) -> CGFloat {
        min(
            max(centerX - width / 2, screen.frame.minX + screenMargin),
            screen.frame.maxX - width - screenMargin
        )
    }
}