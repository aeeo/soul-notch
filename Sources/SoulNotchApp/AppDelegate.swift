import AppKit
import SoulNotchCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: IslandController?
    private var isDemo = false
    private let preferences = Preferences.shared
    /// 热键偏好的异步重注册是否已排队，避免连发通知时重复注册。
    private var pendingHotkeyRegistration = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        let demoMany = arguments.contains("--demo-many")
        let demoSlow = arguments.contains("--demo-slow")
        isDemo = arguments.contains("--demo") || arguments.contains("--preview") || demoMany || demoSlow

        // 只读授权状态：主动弹系统权限框交给首启引导的「打开系统设置」，
        // 避免启动瞬间弹窗与引导窗口叠在一起。
        let trusted = isDemo ? true : AXWalker.isTrusted()
        DebugLog.write("launch trusted=\(trusted) demo=\(isDemo)")

        let island = IslandController(
            demoMode: isDemo,
            demoMany: demoMany,
            demoSlow: demoSlow,
            preferences: preferences
        )
        self.island = island

        installMainMenu()
        installPreferencesObserver()
        // 录制/重置后按偏好重注册时，开合动作仍是岛自己的 toggle。
        HotkeyCoordinator.shared.toggleAction = { [weak self] in self?.island?.toggle() }

        // 截图/演示/脚本路径常常在无人值守时跑，热键冲突弹窗会把它卡死：这些路径只记日志。
        applyHotkeys(alertOnFailure: !isAutomatedLaunch(arguments))

        // 默认开启登录自启：只在打包 .app、用户从未拨过开关时登记一次。
        // 演示/截图/CI 路径不碰系统登录项。
        if !isAutomatedLaunch(arguments) {
            if let message = LaunchAtLogin.shared.enableByDefaultIfNeeded() {
                DebugLog.write("login item default failed: \(message)")
            }
        }

        if !isAutomatedLaunch(arguments) && (!preferences.hasOnboarded || !trusted) {
            // 引导是普通窗口（可以成为 key），岛与全局快捷键照常可用，不阻塞主流程。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                OnboardingWindowController.shared.presentIfNeeded()
            }
        }

        if isDemo || arguments.contains("--show") || arguments.contains("--snapshot") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                island.expand()
            }
        }

        if let index = arguments.firstIndex(of: "--snapshot"), arguments.indices.contains(index + 1) {
            let path = arguments[index + 1]
            // 演示数据是同步的；真实扫描要逐个 App 走辅助功能，给更长的等待。
            let delay = isDemo ? 1.4 : 4.0
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                island.snapshot(to: path)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotkeyCenter.shared.unregisterAll()
    }

    /// App 已在运行时再次打开（Finder 双击、`open -a`）必须给出可见反馈：
    /// 没走完引导或没授权就回到引导，否则打开设置。否则第二次打开看起来像「没反应」。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !isAutomatedLaunch(CommandLine.arguments) else { return true }
        if !preferences.hasOnboarded || !AXWalker.isTrusted() {
            OnboardingWindowController.shared.presentIfNeeded()
        } else {
            SettingsWindowController.shared.show()
        }
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // MARK: - 主菜单

    /// accessory 策略的 App 默认没有主菜单，⌘, 也就没地方挂：装一个只含「设置…」与「退出」的
    /// App 菜单。不注册 Carbon 全局 ⌘,，快捷键只在 App 激活时生效。
    private func installMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        let onboardingItem = NSMenuItem(title: "使用引导…", action: #selector(showOnboarding), keyEquivalent: "")
        onboardingItem.target = self
        appMenu.addItem(onboardingItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            NSMenuItem(
                title: "退出 \(SoulNotch.displayName)",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu
    }

    @objc private func showSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func showOnboarding() {
        OnboardingWindowController.shared.present()
    }

    /// 演示、截图与脚本路径都不弹窗：无人值守时 modal/引导窗口会把进程卡住。
    private func isAutomatedLaunch(_ arguments: [String]) -> Bool {
        isDemo || arguments.contains("--snapshot") || arguments.contains("--show")
    }

    // MARK: - 偏好观察

    /// 两枚热键在偏好里被改（设置页重置、07 的录制）时重注册。
    /// 异步合并成一次：重置两枚会连发两条通知，同步重注册会让失败提示弹两次。
    @objc private func preferencesChanged(_ notification: Notification) {
        guard let key = notification.userInfo?[Preferences.ChangeKey.key] as? String,
              key == Preferences.Key.toggleHotkey || key == Preferences.Key.quitHotkey
        else { return }
        guard !pendingHotkeyRegistration else { return }
        pendingHotkeyRegistration = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingHotkeyRegistration = false
            self.applyHotkeys(alertOnFailure: true)
        }
    }

    private func installPreferencesObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesChanged(_:)),
            name: Preferences.didChangeNotification,
            object: preferences
        )
    }

    // MARK: - 快捷键

    /// 按当前偏好（重新）注册两枚全局快捷键，注册与文案都由 `HotkeyCoordinator` 负责；
    /// 问题非空且 `alertOnFailure` 时才弹窗，录制流程自己不弹。
    func applyHotkeys(alertOnFailure: Bool = true) {
        let problems = HotkeyCoordinator.shared.apply()
        guard !problems.isEmpty else { return }

        let text = problems.joined(separator: "\n")
        DebugLog.write("hotkeys failed \(text)")
        guard alertOnFailure else { return }
        presentAlert(title: "快捷键不可用", text: text)
    }

    // MARK: - 提示

    private func presentAlert(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}