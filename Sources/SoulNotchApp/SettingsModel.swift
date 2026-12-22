import AppKit
import Combine
import SoulNotchCore

/// 辅助功能权限的唯一读写入口：启动时的权限弹窗、岛内权限行与关于页共用同一份 URL 与判定。
enum AccessibilitySettings {
    static let accessibilityURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!

    static func open() {
        NSWorkspace.shared.open(accessibilityURL)
    }

    /// 没授权时先主动请求一次：否则 App 可能还没出现在辅助功能列表里，
    /// 用户点开系统设置也找不到它。引导、岛内权限条目与关于页都走这个入口。
    static func openForTrust() {
        _ = AXWalker.requestTrust()
        open()
    }

    static func isTrusted() -> Bool {
        AXWalker.isTrusted()
    }
}

/// 设置窗口的状态与写偏好入口：视图只读这里的值，写入一律经 `Preferences` 的 setter（钳制、同值不写、发通知）。
final class SettingsStore: NSObject, ObservableObject {
    @Published private(set) var hoverReveal: Bool
    @Published private(set) var hoverDelay: Double
    @Published private(set) var hideDelay: Double
    @Published private(set) var maxWidthRatio: Double
    /// 两枚快捷键用 @Published 展示：录制提交、重置默认都由这里驱动录制框刷新。
    @Published private(set) var toggleHotkey: Hotkey
    @Published private(set) var quitHotkey: Hotkey
    @Published private(set) var accessibilityTrusted: Bool
    /// 登录自启：开关状态以 SMAppService 为准，偏好只做记录。
    @Published private(set) var launchAtLoginEnabled: Bool
    @Published private(set) var launchAtLoginAvailable: Bool
    @Published private(set) var launchAtLoginNote: String?

    private let preferences: Preferences
    private let notificationCenter: NotificationCenter
    private let launchAtLogin: LaunchAtLogin

    init(
        preferences: Preferences = .shared,
        notificationCenter: NotificationCenter = .default,
        launchAtLogin: LaunchAtLogin = .shared
    ) {
        self.preferences = preferences
        self.notificationCenter = notificationCenter
        self.launchAtLogin = launchAtLogin
        self.hoverReveal = preferences.hoverReveal
        self.hoverDelay = preferences.hoverDelay
        self.hideDelay = preferences.hideDelay
        self.maxWidthRatio = preferences.maxWidthRatio
        self.toggleHotkey = preferences.toggleHotkey
        self.quitHotkey = preferences.quitHotkey
        self.accessibilityTrusted = AccessibilitySettings.isTrusted()
        self.launchAtLoginEnabled = launchAtLogin.isEnabled
        self.launchAtLoginAvailable = launchAtLogin.isAvailable
        self.launchAtLoginNote = launchAtLogin.note
        super.init()
        notificationCenter.addObserver(
            self,
            selector: #selector(preferencesChanged(_:)),
            name: Preferences.didChangeNotification,
            object: preferences
        )
        // 启动时把偏好记录对齐系统真实状态（用户可能在系统设置里改过）。
        launchAtLogin.syncPreference()
    }

    deinit {
        notificationCenter.removeObserver(self)
    }

    // MARK: - 写（全部经 Preferences）

    func setHoverReveal(_ value: Bool) {
        preferences.hoverReveal = value
        refresh()
    }

    func setHoverDelay(_ value: Double) {
        preferences.hoverDelay = value
        refresh()
    }

    func setHideDelay(_ value: Double) {
        preferences.hideDelay = value
        refresh()
    }

    func setMaxWidthRatio(_ value: Double) {
        preferences.maxWidthRatio = value
        refresh()
    }

    func resetHotkeysToDefaults() {
        preferences.toggleHotkey = .defaultToggle
        preferences.quitHotkey = .defaultQuit
        refresh()
    }

    /// 拨登录自启开关：真实动作只在 `LaunchAtLogin` 里发生，失败原因回填给视图。
    func setLaunchAtLogin(_ enabled: Bool) {
        let message = launchAtLogin.setEnabled(enabled)
        refreshLaunchAtLogin()
        launchAtLoginNote = message
    }

    // MARK: - 刷新

    func refreshTrust() {
        let trusted = AccessibilitySettings.isTrusted()
        guard trusted != accessibilityTrusted else { return }
        accessibilityTrusted = trusted
    }

    /// 从系统设置回到前台、或开关动作之后重读 SMAppService 状态。
    func refreshLaunchAtLogin() {
        let enabled = launchAtLogin.isEnabled
        let available = launchAtLogin.isAvailable
        let note = launchAtLogin.note
        if launchAtLoginEnabled != enabled { launchAtLoginEnabled = enabled }
        if launchAtLoginAvailable != available { launchAtLoginAvailable = available }
        if launchAtLoginNote != note { launchAtLoginNote = note }
    }

    /// 用 Preferences 的有效值（钳制后）回填。只在值真的变了时赋值：
    /// `@Published` 赋值本身会发 objectWillChange，同值回填会造成无意义刷新。
    func refresh() {
        if hoverReveal != preferences.hoverReveal { hoverReveal = preferences.hoverReveal }
        if hoverDelay != preferences.hoverDelay { hoverDelay = preferences.hoverDelay }
        if hideDelay != preferences.hideDelay { hideDelay = preferences.hideDelay }
        if maxWidthRatio != preferences.maxWidthRatio { maxWidthRatio = preferences.maxWidthRatio }
        if toggleHotkey != preferences.toggleHotkey { toggleHotkey = preferences.toggleHotkey }
        if quitHotkey != preferences.quitHotkey { quitHotkey = preferences.quitHotkey }
    }

    // MARK: - 只读展示

    var toggleHotkeyText: String { toggleHotkey.displayString }
    var quitHotkeyText: String { quitHotkey.displayString }
    var hoverDelayText: String { String(format: "%.2f 秒", preferences.hoverDelay) }
    var hideDelayText: String { String(format: "%.2f 秒", preferences.hideDelay) }
    var maxWidthText: String { "\(Int((preferences.maxWidthRatio * 100).rounded()))%" }

    /// 设置页两行共用：当前角色的组合与另一枚（录制时用来拒绝重复组合）。
    func hotkey(for role: HotkeyRole) -> Hotkey {
        switch role {
        case .toggle: return toggleHotkey
        case .quit: return quitHotkey
        }
    }

    func otherHotkey(for role: HotkeyRole) -> Hotkey {
        hotkey(for: role.other)
    }

    // MARK: - 观察

    /// 外部改动（07 的录制、直接重置偏好）也要回填；两枚热键也是 @Published，
    /// 赋值已覆盖刷新，不再额外发 objectWillChange。
    @objc private func preferencesChanged(_ notification: Notification) {
        refresh()
    }
}
