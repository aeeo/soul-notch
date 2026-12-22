import AppKit
import SoulNotchCore

// MARK: - 卸载清理

/// 把系统状态翻成机读的短名，注销前后各打印一次，脚本与人都能看见。
func loginItemStatusName(_ state: LaunchAtLoginState) -> String {
    switch state {
    case .enabled: return "enabled"
    case .disabled: return "disabled"
    case .requiresApproval: return "requiresApproval"
    case .unsupported: return "unsupported"
    }
}

/// 注销登录项后返回退出码，供 `--uninstall-login-item` 使用。
///
/// 这个函数不创建 `NSApplication`，也不碰 App 的窗口、偏好与辅助功能；
/// 唯一动作是 `SMAppService.mainApp.unregister()`。测试传入假 `LoginItemService`，
/// 真实系统调用只发生在打包 `.app` 内执行该分支时。
///
/// - 不在 `.app` 里：不调 `SMAppService`，原因写 stderr，退出码 2。
/// - 未登记（`.disabled`）：没有可注销的东西，打印前后状态后退出码 0。
/// - 注销抛错或注销后仍是 `.enabled` / `.requiresApproval`：原因写 stderr，退出码 2。
func runUninstallLoginItem(
    service: LoginItemService = SystemLoginItemService(),
    out: (String) -> Void = { print($0) },
    err: (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
) -> Int32 {
    guard service.isBundledApp else {
        err("登录项未清理：当前不在 .app 里运行，SMAppService 不可用。")
        return 2
    }

    let before = service.systemState
    out("注销前 status=\(loginItemStatusName(before))")

    guard before != .disabled else {
        out("注销后 status=disabled")
        out("登录项本来就没有登记，无需清理。")
        return 0
    }

    do {
        try service.unregister()
    } catch {
        err("登录项未清理：注销 SMAppService.mainApp 失败（\(error.localizedDescription)）。")
        err("请去 系统设置 › 通用 › 登录项 移除 SoulNotch。")
        return 2
    }

    let after = service.systemState
    out("注销后 status=\(loginItemStatusName(after))")
    guard after == .disabled else {
        err("登录项未清理：注销后 status 仍为 \(loginItemStatusName(after))。")
        err("请去 系统设置 › 通用 › 登录项 移除 SoulNotch。")
        return 2
    }

    out("登录项已注销。")
    return 0
}

// 卸载清理：注销登录项后立即退出，不创建 NSApplication（避免无人值守时挂住）。
if CommandLine.arguments.contains("--uninstall-login-item") {
    exit(runUninstallLoginItem())
}

// 诊断：打印当前被藏起来的项后退出，不创建窗口。
if CommandLine.arguments.contains("--dump") {
    let result = Scanner.scan()
    let hidden = Classifier.displayOrder(result.items.filter { !$0.isReachable && !$0.raw.isPlaceholder })
    print("trusted=\(AXWalker.isTrusted()) screens=\(result.screens.count) hidden=\(hidden.count)")
    for item in hidden {
        print("  \(item.displayName) | \(item.raw.appName) | \(item.state.rawValue)")
    }
    exit(0)
}

// 演示数据：没有辅助功能权限也能验证渲染与动画。
if CommandLine.arguments.contains("--demo-dump") {
    let report = StatusReport(scan: DemoData.scan())
    if let data = try? report.jsonData() {
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
    exit(0)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()