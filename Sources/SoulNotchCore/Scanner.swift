import AppKit
import Foundation

/// 扫描 + 判定的唯一入口。CLI 与 App 都调它，保证两边看到同一份世界。
public enum Scanner {
    /// 同步扫一次。调用方负责放到后台队列，不要在主线程调。
    public static func scan(
        excluding excluded: Set<pid_t> = [],
        timeout: Float = 0.25,
        screens: [ScreenGeometry]? = nil,
        space: AXSpace? = nil
    ) -> ScanResult {
        let trusted = AXWalker.isTrusted()
        let screens = screens ?? ScreenGeometry.current()
        let space = space ?? AXSpace.current()
        guard trusted else {
            return ScanResult(
                items: [],
                screens: screens,
                space: space,
                accessibilityTrusted: false
            )
        }
        let raw = AXWalker.items(timeout: timeout, excluding: excluded)
        let classified = Classifier.classify(items: raw, screens: screens, space: space)
        return ScanResult(
            items: classified,
            screens: screens,
            space: space,
            accessibilityTrusted: true
        )
    }
}

/// 没有辅助功能权限时也能演示与截图用的假数据。
///
/// 只用于 `--demo` / `--preview` 与界面开发；正常路径永远走真实扫描。
public enum DemoData {
    public static func scan(screens: [ScreenGeometry]? = nil) -> ScanResult {
        let screens = screens ?? ScreenGeometry.current()
        let space = AXSpace.current()
        let screen = screens.first(where: \.hasNotch) ?? screens.first

        func raw(
            _ appName: String,
            bundle: String?,
            detail: String,
            frame: CGRect?,
            order: Int,
            pid: pid_t,
            role: String = "AXMenuBarItem"
        ) -> RawItem {
            RawItem(
                pid: pid,
                appName: appName,
                bundleID: bundle,
                title: "",
                detail: detail,
                frameAX: frame,
                actions: ["AXPress"],
                order: order,
                role: role,
                subrole: "AXMenuBarItemSubrole"
            )
        }

        let bandY = space.axRect(fromNS: screen?.menuBarBand ?? .zero).minY
        let notchX = screen?.notch.map { space.axRect(fromNS: $0).minX } ?? 720

        let items: [MenuBarItem] = [
            MenuBarItem(
                raw: raw("Control Center", bundle: "com.apple.controlcenter", detail: "Wi‑Fi", frame: CGRect(x: 1380, y: bandY, width: 30, height: 24), order: 0, pid: 400),
                state: .visible, screen: screen, symbol: "wifi"
            ),
            MenuBarItem(
                raw: raw("Control Center", bundle: "com.apple.controlcenter", detail: "电池", frame: CGRect(x: 1412, y: bandY, width: 32, height: 24), order: 1, pid: 400),
                state: .visible, screen: screen, symbol: "battery.100"
            ),
            MenuBarItem(
                raw: raw("Control Center", bundle: "com.apple.controlcenter", detail: "时钟", frame: CGRect(x: notchX + 40, y: bandY, width: 62, height: 24), order: 2, pid: 400),
                state: .behindNotch, screen: screen, symbol: "clock"
            ),
            MenuBarItem(
                raw: raw("输入法", bundle: "com.apple.TextInputMenuAgent", detail: "拼音", frame: CGRect(x: 1300, y: bandY, width: 32, height: 24), order: 0, pid: 512),
                state: .visible, screen: screen, symbol: "textformat"
            ),
            MenuBarItem(
                raw: raw("ToDesk", bundle: "com.todesk.todesk", detail: "ToDesk", frame: CGRect(x: 760, y: 607, width: 24, height: 24), order: 0, pid: 900),
                state: .offBar, screen: screen
            ),
            MenuBarItem(
                raw: raw("vivo 办公套件", bundle: "com.vivo.office", detail: "vivo 办公套件", frame: CGRect(x: 755, y: 607, width: 24, height: 24), order: 0, pid: 901),
                state: .offBar, screen: screen
            ),
            MenuBarItem(
                raw: raw("Control Center", bundle: "com.apple.controlcenter", detail: "专注", frame: CGRect(x: 1100, y: bandY, width: 28, height: 24), order: 3, pid: 400),
                state: .offBar, screen: screen, symbol: "moon.fill"
            ),
            MenuBarItem(
                raw: raw("CleanMyMac", bundle: "com.macpaw.CleanMyMac", detail: "CleanMyMac", frame: CGRect(x: 1000, y: bandY, width: 26, height: 24), order: 0, pid: 902),
                state: .behindNotch, screen: screen
            ),
        ]
        return ScanResult(
            items: items,
            screens: screens,
            space: space,
            accessibilityTrusted: true
        )
    }

    /// 只有演示/布局自检用：把当前演示里的隐藏项复制几轮，验证「很多项也要排一行」。
    public static func manyHidden(screens: [ScreenGeometry]? = nil, copies: Int = 4) -> ScanResult {
        let base = scan(screens: screens)
        var items: [MenuBarItem] = []
        for round in 0..<max(copies, 1) {
            for item in base.items where item.isHidden {
                let suffix = round == 0 ? "" : " \(round + 1)"
                let raw = RawItem(
                    pid: item.raw.pid + pid_t(round * 1000),
                    appName: item.raw.appName,
                    bundleID: item.raw.bundleID,
                    title: item.raw.title,
                    detail: item.displayName + suffix,
                    frameAX: item.raw.frameAX,
                    actions: item.raw.actions,
                    order: item.raw.order + round * 10,
                    role: item.raw.role,
                    subrole: item.raw.subrole
                )
                items.append(MenuBarItem(raw: raw, state: .offBar, screen: item.screen, symbol: item.symbol))
            }
        }
        return ScanResult(
            items: items,
            screens: base.screens,
            space: base.space,
            accessibilityTrusted: true
        )
    }
}
