import Carbon.HIToolbox
import XCTest

@testable import SoulNotchApp

final class SettingsModelTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var center: NotificationCenter!
    private var preferences: Preferences!
    private var store: SettingsStore!

    override func setUp() {
        super.setUp()
        // 固定 suite：测试绝不碰 .standard，tearDown 连 plist 一起清；不建窗口、不碰 NSApplication。
        suiteName = TemporaryDefaults.settingsModel
        defaults = TemporaryDefaults.makeSuite(suiteName)
        center = NotificationCenter()
        preferences = Preferences(defaults: defaults, notificationCenter: center)
        store = SettingsStore(preferences: preferences, notificationCenter: center)
    }

    override func tearDown() {
        store = nil
        TemporaryDefaults.cleanUp(defaults, named: suiteName)
        defaults = nil
        center = nil
        preferences = nil
        super.tearDown()
    }

    func testStoreClampsThroughPreferencesAndNotifies() {
        let recorder = SettingsChangeRecorder()
        let token = center.addObserver(
            forName: Preferences.didChangeNotification,
            object: preferences,
            queue: nil
        ) { notification in
            if let key = notification.userInfo?[Preferences.ChangeKey.key] as? String {
                recorder.keys.append(key)
            }
        }
        defer { center.removeObserver(token) }

        store.setHoverDelay(6)
        XCTAssertEqual(store.hoverDelay, 5, accuracy: 0.0001)
        XCTAssertEqual(preferences.hoverDelay, 5, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.hoverDelay), 5, accuracy: 0.0001)
        XCTAssertEqual(recorder.keys, [Preferences.Key.hoverDelay])

        store.setHideDelay(-1)
        XCTAssertEqual(store.hideDelay, 0, accuracy: 0.0001)
        XCTAssertEqual(store.hideDelayText, "0.00 秒")
        store.setHideDelay(0.3)
        XCTAssertEqual(store.hideDelay, 0.3, accuracy: 0.0001)
        XCTAssertEqual(store.hideDelayText, "0.30 秒")

        store.setMaxWidthRatio(-0.1)
        XCTAssertEqual(store.maxWidthRatio, 0, accuracy: 0.0001)
        XCTAssertEqual(preferences.maxWidthRatio, 0, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.maxWidthRatio), 0, accuracy: 0.0001)

        store.setHoverReveal(false)
        XCTAssertFalse(store.hoverReveal)
        XCTAssertFalse(preferences.hoverReveal)

        // 值域内再写一次，展示断言取 80%。
        store.setMaxWidthRatio(0.8)
        XCTAssertEqual(store.maxWidthRatio, 0.8, accuracy: 0.0001)

        XCTAssertEqual(store.hoverDelayText, "5.00 秒")
        XCTAssertEqual(store.maxWidthText, "80%")
    }

    func testResetHotkeysRestoresDefaultsAndIsIdempotent() {
        preferences.toggleHotkey = Hotkey(keyCode: UInt32(kVK_ANSI_J), modifiers: [.control, .command])
        preferences.quitHotkey = Hotkey(keyCode: UInt32(kVK_F12), modifiers: [.option, .shift])
        XCTAssertNotEqual(preferences.toggleHotkey, Hotkey.defaultToggle)
        XCTAssertNotEqual(preferences.quitHotkey, Hotkey.defaultQuit)

        let recorder = SettingsChangeRecorder()
        let token = center.addObserver(
            forName: Preferences.didChangeNotification,
            object: preferences,
            queue: nil
        ) { notification in
            if let key = notification.userInfo?[Preferences.ChangeKey.key] as? String {
                recorder.keys.append(key)
            }
        }
        defer { center.removeObserver(token) }

        store.resetHotkeysToDefaults()
        XCTAssertEqual(preferences.toggleHotkey, Hotkey.defaultToggle)
        XCTAssertEqual(preferences.quitHotkey, Hotkey.defaultQuit)
        XCTAssertEqual(recorder.keys, [Preferences.Key.toggleHotkey, Preferences.Key.quitHotkey])
        XCTAssertEqual(store.toggleHotkeyText, "⌃⌥N")
        XCTAssertEqual(store.quitHotkeyText, "⌃⌥Q")

        // 同值再重置：Preferences 同值不写，通知数不变。
        let count = recorder.keys.count
        store.resetHotkeysToDefaults()
        XCTAssertEqual(recorder.keys.count, count)
    }

    func testLaunchAtLoginToggleFollowsSystemStateAndShowsReason() {
        let service = SettingsLoginItemService()
        let launch = LaunchAtLogin(service: service, preferences: preferences)
        let local = SettingsStore(preferences: preferences, notificationCenter: center, launchAtLogin: launch)

        XCTAssertTrue(local.launchAtLoginAvailable)
        XCTAssertFalse(local.launchAtLoginEnabled)
        XCTAssertNil(local.launchAtLoginNote)

        local.setLaunchAtLogin(true)
        XCTAssertTrue(local.launchAtLoginEnabled)
        XCTAssertTrue(preferences.launchAtLogin)
        XCTAssertNil(local.launchAtLoginNote)

        local.setLaunchAtLogin(false)
        XCTAssertFalse(local.launchAtLoginEnabled)
        XCTAssertFalse(preferences.launchAtLogin)

        service.registerError = SettingsLoginItemError("用户拒绝")
        local.setLaunchAtLogin(true)
        XCTAssertFalse(local.launchAtLoginEnabled, "失败要拨回真实状态")
        XCTAssertTrue(local.launchAtLoginNote?.contains("用户拒绝") == true, local.launchAtLoginNote ?? "nil")
    }

    func testLaunchAtLoginIsUnavailableOutsideApp() {
        let service = SettingsLoginItemService()
        service.isBundledApp = false
        let launch = LaunchAtLogin(service: service, preferences: preferences)
        let local = SettingsStore(preferences: preferences, notificationCenter: center, launchAtLogin: launch)

        XCTAssertFalse(local.launchAtLoginAvailable)
        XCTAssertFalse(local.launchAtLoginEnabled)
        XCTAssertEqual(local.launchAtLoginNote, LaunchAtLogin.unsupportedMessage)
    }

    func testAccessibilityURLPointsToPrivacyPane() {
        XCTAssertEqual(
            AccessibilitySettings.accessibilityURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        )
    }
}

/// 测试用通知收集器：闭包里只读捕获实例、改它的属性，避免可变捕获变量在并发检查下报警。
private final class SettingsChangeRecorder {
    var keys: [String] = []
}

// MARK: - 登录项替身

private struct SettingsLoginItemError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

private final class SettingsLoginItemService: LoginItemService {
    var isBundledApp = true
    var systemState: LaunchAtLoginState = .disabled
    var registerError: Error?

    func register() throws {
        if let registerError { throw registerError }
        systemState = .enabled
    }

    func unregister() throws {
        systemState = .disabled
    }
}