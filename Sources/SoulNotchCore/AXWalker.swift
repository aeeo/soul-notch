import AppKit
import ApplicationServices

/// 向一个状态项发过一次 AXPress 之后的结果。
public struct PressOutcome: Sendable {
    public let item: RawItem
    /// AXPress 的原始 `AXError`。`0` 是成功；不少 App 会返回失败码却照样弹出面板，
    /// 所以真正的判据是 `verified`。
    public let errorCode: Int
    /// 按下之后，目标 App 是否多出一个菜单/面板级窗口。
    public let verified: Bool

    /// 至少有一个信号说明动作送达了。
    public var sent: Bool { errorCode == 0 || verified }
}

/// 全仓唯一接触辅助功能 API 的地方。
///
/// 读保持「笨」：只返回原始记录，判定交给 `Classifier`。
/// 唯一的写是 `press`，只对用户选中的那一项发一次。
public enum AXWalker {
    /// 本进程是否拿到辅助功能授权。
    public static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// 主动把系统授权弹窗调出来。授权前 App 可能还不在列表里，先问再引导。
    @discardableResult
    public static func requestTrust() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// 扫描所有运行中 App 的状态项。
    ///
    /// - Parameters:
    ///   - timeout: 单个 App 的辅助功能消息超时（秒）。忙的 App 宁可直接放弃，
    ///     也不能让它拖住整次扫描。
    ///   - excluding: 不扫描的 pid（把自己排除掉）。
    public static func items(
        timeout: Float = 0.25,
        excluding excluded: Set<pid_t> = []
    ) -> [RawItem] {
        var result: [RawItem] = []
        enumerate(timeout: timeout, excluding: excluded) { element, app, index in
            if let item = makeItem(element, app: app, index: index, timeout: timeout) {
                result.append(item)
            }
            return false
        }
        return result
    }

    /// 按用户给的查询词按下最匹配的一项。
    ///
    /// 匹配顺序：App 名精确、bundle id 精确、App 名前缀、包含、项名/描述包含。
    /// 同分时保持扫描顺序。
    public static func press(
        query: String,
        timeout: Float = 0.25,
        settleMilliseconds: UInt32 = 220
    ) -> PressOutcome? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        return press(timeout: timeout, settleMilliseconds: settleMilliseconds) { item in
            matchRank(item, needle: needle)
        }
    }

    /// 按 `RawItem.identifier` 精确按下，给已经持有扫描结果的调用方用。
    public static func press(
        identifier: String,
        timeout: Float = 0.25,
        settleMilliseconds: UInt32 = 220
    ) -> PressOutcome? {
        guard !identifier.isEmpty else { return nil }
        return press(timeout: timeout, settleMilliseconds: settleMilliseconds) { item in
            item.identifier == identifier ? 0 : nil
        }
    }

    /// 按原始项精确匹配后按下：identifier 精确 > 非空名字相等 > 同 order 兜底；
    /// bundle 必须一致；都没命中就返回 nil（宁可不按，也不按错同一 App 的另一项）。
    public static func press(
        item: RawItem,
        timeout: Float = 0.25,
        settleMilliseconds: UInt32 = 220
    ) -> PressOutcome? {
        press(timeout: timeout, settleMilliseconds: settleMilliseconds) { candidate in
            rank(candidate, against: item)
        }
    }

    /// 纯匹配函数，给单测直接覆盖。注意 AXTitle 在真实菜单栏项里几乎全为空，
    /// 不能拿空 title 相等当「同一项」的证据。
    static func rank(_ candidate: RawItem, against target: RawItem) -> Int? {
        guard let bundle = candidate.bundleID, bundle == target.bundleID else { return nil }
        if candidate.identifier == target.identifier { return 0 }
        if !target.detail.isEmpty, candidate.detail == target.detail { return 1 }
        if !target.title.isEmpty, candidate.title == target.title { return 1 }
        if candidate.order == target.order { return 2 }
        return nil
    }

    /// 判断某个 pid 是否新增了菜单类窗口。返回按下前后的窗口 ID 集合。
    public static func menuLikeWindows(pid: pid_t) -> Set<CGWindowID> {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var result: Set<CGWindowID> = []
        for window in list {
            // CGWindowList 的数值都是 CFNumber；逐级退让，别让一次失败的
            // 桥接把「菜单已弹出」误判成「没送达」。
            guard let ownerPID = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  ownerPID == pid,
                  let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer >= 100
            else { continue }
            if let number = window[kCGWindowNumber as String] as? NSNumber {
                result.insert(CGWindowID(number.uint32Value))
            } else if let number = window[kCGWindowNumber as String] as? UInt32 {
                result.insert(CGWindowID(number))
            }
        }
        return result
    }

    /// 共享的按下路径：收集候选、按最优项按下、用「目标 App 是否新增菜单窗口」校验。
    private static func press(
        timeout: Float,
        settleMilliseconds: UInt32,
        rank: (RawItem) -> Int?
    ) -> PressOutcome? {
        var candidates: [(rank: Int, item: RawItem, element: AXUIElement)] = []
        enumerate(timeout: timeout, excluding: []) { element, app, index in
            guard let item = makeItem(element, app: app, index: index, timeout: timeout) else {
                return false
            }
            if let value = rank(item) {
                candidates.append((value, item, element))
            }
            return false
        }

        guard let best = candidates.min(by: { $0.rank < $1.rank }) else { return nil }

        // 只有 App 真的支持 AXPress 才发动作；否则返回一个明确的「没送到」。
        guard best.item.isPressable else {
            return PressOutcome(item: best.item, errorCode: -1, verified: false)
        }

        let before = menuLikeWindows(pid: best.item.pid)
        let error = AXUIElementPerformAction(best.element, kAXPressAction as CFString)
        usleep(settleMilliseconds * 1000)
        let after = menuLikeWindows(pid: best.item.pid)

        return PressOutcome(
            item: best.item,
            errorCode: Int(error.rawValue),
            verified: !after.subtracting(before).isEmpty
        )
    }

    // MARK: - 匹配

    private static func matchRank(_ item: RawItem, needle: String) -> Int? {
        let app = item.appName.lowercased()
        let bundle = (item.bundleID ?? "").lowercased()
        let title = item.title.lowercased()
        let detail = item.detail.lowercased()

        if app == needle { return 0 }
        if bundle == needle { return 1 }
        if app.hasPrefix(needle) { return 2 }
        if app.contains(needle) || bundle.contains(needle) { return 3 }
        if title.contains(needle) || detail.contains(needle) { return 4 }
        return nil
    }

    // MARK: - 遍历

    /// 访问每个运行中 App 的状态项。`visit` 返回 true 表示提前结束。
    private static func enumerate(
        timeout: Float,
        excluding excluded: Set<pid_t>,
        _ visit: (AXUIElement, NSRunningApplication, Int) -> Bool
    ) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for app in NSWorkspace.shared.runningApplications {
            guard !app.isTerminated, app.processIdentifier != ownPID,
                  !excluded.contains(app.processIdentifier)
            else { continue }

            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            _ = AXUIElementSetMessagingTimeout(axApp, timeout)

            guard let barRef = copyAttribute(axApp, "AXExtrasMenuBar"),
                  CFGetTypeID(barRef) == AXUIElementGetTypeID()
            else {
                continue
            }
            let bar = barRef as! AXUIElement
            _ = AXUIElementSetMessagingTimeout(bar, timeout)

            guard let children = copyAttribute(bar, "AXChildren") as? [AXUIElement] else {
                continue
            }

            for (index, child) in children.enumerated() where visit(child, app, index) {
                return
            }
        }
    }

    private static func makeItem(
        _ element: AXUIElement,
        app: NSRunningApplication,
        index: Int,
        timeout: Float
    ) -> RawItem? {
        _ = AXUIElementSetMessagingTimeout(element, timeout)

        let role = copyAttribute(element, "AXRole") as? String ?? ""
        let subrole = copyAttribute(element, "AXSubrole") as? String ?? ""
        let actions = actionNames(of: element)

        // 真正的菜单栏项是 AXMenuBarItem；其余只要响应 AXPress 也留下，
        // 免得自绘状态的项被漏掉。
        guard role == "AXMenuBarItem" || actions.contains("AXPress") else { return nil }

        let title = copyAttribute(element, "AXTitle") as? String ?? ""
        let detail = copyAttribute(element, "AXDescription") as? String ?? ""
        let frame = frame(of: element)

        return RawItem(
            pid: app.processIdentifier,
            appName: app.localizedName ?? app.bundleIdentifier ?? "pid \(app.processIdentifier)",
            bundleID: app.bundleIdentifier,
            title: title,
            detail: detail,
            frameAX: frame,
            actions: actions,
            order: index,
            role: role,
            subrole: subrole
        )
    }

    // MARK: - 属性读取

    private static func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard error == .success else { return nil }
        return value
    }

    private static func actionNames(of element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard
            let positionRef = copyAttribute(element, "AXPosition"),
            CFGetTypeID(positionRef) == AXValueGetTypeID(),
            let sizeRef = copyAttribute(element, "AXSize"),
            CFGetTypeID(sizeRef) == AXValueGetTypeID()
        else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size),
              size.width >= 0, size.height >= 0
        else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
