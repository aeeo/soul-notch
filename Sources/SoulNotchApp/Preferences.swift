import Foundation

/// 偏好读写：只落 `UserDefaults.standard`（App 内即 bundle domain），不写系统设置。
/// 值域在这里钳制，读值先判存在（`bool(forKey:)` / `double(forKey:)` 缺键时返回 false / 0），
/// 写值与当前有效值相同则不写、不发通知。
final class Preferences {
    static let shared = Preferences()

    static let didChangeNotification = Notification.Name("io.github.aeeo.SoulNotch.preferencesDidChange")

    enum Key {
        static let hoverReveal = "hoverReveal"
        static let hoverDelay = "hoverDelay"
        static let hideDelay = "hideDelay"
        static let maxWidthRatio = "maxWidthRatio"
        static let toggleHotkey = "toggleHotkey"
        static let quitHotkey = "quitHotkey"
        static let launchAtLogin = "launchAtLogin"
        static let launchAtLoginChosen = "launchAtLoginChosen"
        static let launchAtLoginDefaulted = "launchAtLoginDefaulted"
        static let hasOnboarded = "hasOnboarded"
    }

    enum ChangeKey {
        static let key = "key"
    }

    static let defaultHoverReveal = true
    static let defaultHoverDelay: TimeInterval = 0
    static let defaultHideDelay: TimeInterval = 0
    static let defaultMaxWidthRatio: Double = 0.8
    static let hoverDelayRange: ClosedRange<Double> = 0...5
    static let hideDelayRange: ClosedRange<Double> = 0...5
    static let maxWidthRatioRange: ClosedRange<Double> = 0...0.9

    private let defaults: UserDefaults
    private let notificationCenter: NotificationCenter

    init(defaults: UserDefaults = .standard, notificationCenter: NotificationCenter = .default) {
        self.defaults = defaults
        self.notificationCenter = notificationCenter
    }

    // MARK: - 值

    var hoverReveal: Bool {
        get {
            guard defaults.object(forKey: Key.hoverReveal) != nil else { return Self.defaultHoverReveal }
            return defaults.bool(forKey: Key.hoverReveal)
        }
        set {
            guard newValue != hoverReveal else { return }
            defaults.set(newValue, forKey: Key.hoverReveal)
            notify(Key.hoverReveal)
        }
    }

    var hoverDelay: TimeInterval {
        get {
            guard defaults.object(forKey: Key.hoverDelay) != nil else { return Self.defaultHoverDelay }
            return Self.clampHoverDelay(defaults.double(forKey: Key.hoverDelay))
        }
        set {
            let value = Self.clampHoverDelay(newValue)
            guard value != hoverDelay else { return }
            defaults.set(value, forKey: Key.hoverDelay)
            notify(Key.hoverDelay)
        }
    }

    /// 鼠标离开岛之后多久收起。
    var hideDelay: TimeInterval {
        get {
            guard defaults.object(forKey: Key.hideDelay) != nil else { return Self.defaultHideDelay }
            return Self.clampHideDelay(defaults.double(forKey: Key.hideDelay))
        }
        set {
            let value = Self.clampHideDelay(newValue)
            guard value != hideDelay else { return }
            defaults.set(value, forKey: Key.hideDelay)
            notify(Key.hideDelay)
        }
    }

    var maxWidthRatio: Double {
        get {
            guard defaults.object(forKey: Key.maxWidthRatio) != nil else { return Self.defaultMaxWidthRatio }
            return Self.clampMaxWidthRatio(defaults.double(forKey: Key.maxWidthRatio))
        }
        set {
            let value = Self.clampMaxWidthRatio(newValue)
            guard value != maxWidthRatio else { return }
            defaults.set(value, forKey: Key.maxWidthRatio)
            notify(Key.maxWidthRatio)
        }
    }

    var toggleHotkey: Hotkey {
        get { hotkey(forKey: Key.toggleHotkey, fallback: .defaultToggle) }
        set { set(hotkey: newValue, forKey: Key.toggleHotkey, current: toggleHotkey) }
    }

    var quitHotkey: Hotkey {
        get { hotkey(forKey: Key.quitHotkey, fallback: .defaultQuit) }
        set { set(hotkey: newValue, forKey: Key.quitHotkey, current: quitHotkey) }
    }

    /// 登录自启的**记录**：真实状态以 `LaunchAtLogin.state`（SMAppService）为准，
    /// 这里只在系统动作成功后同步一份，供测试与排查读取，绝不拿来决定是否注册。
    var launchAtLogin: Bool {
        get {
            guard defaults.object(forKey: Key.launchAtLogin) != nil else { return false }
            return defaults.bool(forKey: Key.launchAtLogin)
        }
        set {
            guard newValue != launchAtLogin else { return }
            defaults.set(newValue, forKey: Key.launchAtLogin)
            notify(Key.launchAtLogin)
        }
    }

    /// 用户是否亲手拨过登录自启开关；拨过之后不再执行「首次启动默认开启」。
    var launchAtLoginChosen: Bool {
        get {
            guard defaults.object(forKey: Key.launchAtLoginChosen) != nil else { return false }
            return defaults.bool(forKey: Key.launchAtLoginChosen)
        }
        set {
            guard newValue != launchAtLoginChosen else { return }
            defaults.set(newValue, forKey: Key.launchAtLoginChosen)
            notify(Key.launchAtLoginChosen)
        }
    }

    /// 「默认开启一次」是否已经尝试过；无论成败都只尝试一次，避免每次启动反复登记。
    var launchAtLoginDefaulted: Bool {
        get {
            guard defaults.object(forKey: Key.launchAtLoginDefaulted) != nil else { return false }
            return defaults.bool(forKey: Key.launchAtLoginDefaulted)
        }
        set {
            guard newValue != launchAtLoginDefaulted else { return }
            defaults.set(newValue, forKey: Key.launchAtLoginDefaulted)
            notify(Key.launchAtLoginDefaulted)
        }
    }

    /// 首启引导是否已经走完；「稍后」关闭不写，下次启动继续出现。
    var hasOnboarded: Bool {
        get {
            guard defaults.object(forKey: Key.hasOnboarded) != nil else { return false }
            return defaults.bool(forKey: Key.hasOnboarded)
        }
        set {
            guard newValue != hasOnboarded else { return }
            defaults.set(newValue, forKey: Key.hasOnboarded)
            notify(Key.hasOnboarded)
        }
    }

    // MARK: - 钳制

    static func clampHoverDelay(_ value: Double) -> Double {
        guard value.isFinite else { return defaultHoverDelay }
        return min(max(value, hoverDelayRange.lowerBound), hoverDelayRange.upperBound)
    }

    static func clampHideDelay(_ value: Double) -> Double {
        guard value.isFinite else { return defaultHideDelay }
        return min(max(value, hideDelayRange.lowerBound), hideDelayRange.upperBound)
    }

    static func clampMaxWidthRatio(_ value: Double) -> Double {
        guard value.isFinite else { return defaultMaxWidthRatio }
        return min(max(value, maxWidthRatioRange.lowerBound), maxWidthRatioRange.upperBound)
    }

    // MARK: - 内部

    private func hotkey(forKey key: String, fallback: Hotkey) -> Hotkey {
        guard let data = defaults.data(forKey: key),
              let hotkey = try? JSONDecoder().decode(Hotkey.self, from: data)
        else { return fallback }
        return hotkey
    }

    private func set(hotkey: Hotkey, forKey key: String, current: Hotkey) {
        guard hotkey != current else { return }
        guard let data = try? JSONEncoder().encode(hotkey) else { return }
        defaults.set(data, forKey: key)
        notify(key)
    }

    private func notify(_ key: String) {
        notificationCenter.post(
            name: Self.didChangeNotification,
            object: self,
            userInfo: [ChangeKey.key: key]
        )
    }
}