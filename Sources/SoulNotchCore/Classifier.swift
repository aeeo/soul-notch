import CoreGraphics

/// 把观测到的 frame 变成位置判定。纯函数：不碰窗口服务、不碰辅助功能，
/// 只用传入的 frames 与 screens，全部可单测。
///
/// 判定不只看坐标。实测 ToDesk 的项在旧机上报 `(760, 607)`、本机上报 `(7, 831)`，
/// 都离真实菜单位置很远；控制中心的空占位项报 `(0, 832, 0, 0)`。
/// 所以顺序是：有没有可用坐标 → 落在哪个屏 → 只被刘海遮住多少 → 是否在菜单栏带。
public enum Classifier {
    /// 判定一个状态项。
    ///
    /// - Parameters:
    ///   - frameAX: 辅助功能坐标里的 frame。
    ///   - screens: 所有显示器，AppKit 坐标。
    ///   - space: 本机的 AppKit ↔ 辅助功能换算。
    ///   - tolerance: 边界容差（点）。
    ///   - notchCoverage: 刘海至少盖住多少比例才判 `behindNotch`；否则算 `visible`。
    ///     半边压在刘海边缘上的项仍然能点到，不能一律算「被挡住」。
    public static func classify(
        frameAX: CGRect?,
        screens: [ScreenGeometry],
        space: AXSpace,
        tolerance: CGFloat = 2,
        notchCoverage: CGFloat = 0.5
    ) -> (ItemState, ScreenGeometry?) {
        guard let frameAX, frameAX.width >= 1, frameAX.height >= 1 else {
            return (.noFrame, nil)
        }

        let frameNS = space.nsRect(fromAX: frameAX)
        let center = CGPoint(x: frameNS.midX, y: frameNS.midY)
        guard let screen = screens.first(where: {
            $0.frame.insetBy(dx: -tolerance, dy: -tolerance).contains(center)
        }) else {
            return (.offBar, nil)
        }

        // 先看刘海：盖住一半以上宽度才算「够不着」，否则仍算可见。
        if let notch = screen.notch,
           notch.insetBy(dx: -tolerance, dy: -tolerance).intersects(frameNS) {
            let overlap = notch.intersection(frameNS)
            let covered = overlap.width / max(frameNS.width, 1)
            if covered >= notchCoverage {
                return (.behindNotch, screen)
            }
            return (.visible, screen)
        }

        if screen.menuBarBand.insetBy(dx: -tolerance, dy: -tolerance).intersects(frameNS) {
            return (.visible, screen)
        }

        return (.offBar, screen)
    }

    /// 批量判定，保持输入顺序，并顺带补上系统项的符号。
    public static func classify(
        items: [RawItem],
        screens: [ScreenGeometry],
        space: AXSpace
    ) -> [MenuBarItem] {
        items.map { item in
            let (state, screen) = classify(
                frameAX: item.frameAX,
                screens: screens,
                space: space
            )
            return MenuBarItem(
                raw: item,
                state: state,
                screen: screen,
                symbol: ItemSymbol.symbol(for: item)
            )
        }
    }

    /// 抽屉/CLI 列表用的排序：被迫藏起来的在前，其余按名字。
    /// 纯函数，不依赖扫描结果之外的状态。
    public static func displayOrder(_ items: [MenuBarItem]) -> [MenuBarItem] {
        items.sorted { lhs, rhs in
            if lhs.isHidden != rhs.isHidden { return lhs.isHidden }
            let byName = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if byName != .orderedSame { return byName == .orderedAscending }
            let byApp = lhs.raw.appName.localizedCaseInsensitiveCompare(rhs.raw.appName)
            if byApp != .orderedSame { return byApp == .orderedAscending }
            return lhs.raw.order < rhs.raw.order
        }
    }
}