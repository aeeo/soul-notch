import Carbon.HIToolbox
import XCTest

@testable import SoulNotchApp

final class PreferencesTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var center: NotificationCenter!
    private var preferences: Preferences!

    override func setUp() {
        super.setUp()
        // 固定 suite：测试绝不碰 .standard，tearDown 连 plist 一起清。
        suiteName = TemporaryDefaults.preferences
        defaults = TemporaryDefaults.makeSuite(suiteName)
        center = NotificationCenter()
        preferences = Preferences(defaults: defaults, notificationCenter: center)
    }

    override func tearDown() {
        TemporaryDefaults.cleanUp(defaults, named: suiteName)
        defaults = nil
        center = nil
        preferences = nil
        super.tearDown()
    }

    func testEmptySuiteUsesDocumentedDefaults() {
        XCTAssertTrue(preferences.hoverReveal)
        XCTAssertEqual(preferences.hoverDelay, 0, accuracy: 0.0001)
        XCTAssertEqual(preferences.hideDelay, 0, accuracy: 0.0001)
        XCTAssertEqual(preferences.maxWidthRatio, 0.8, accuracy: 0.0001)
        XCTAssertEqual(preferences.toggleHotkey, Hotkey.defaultToggle)
        XCTAssertEqual(preferences.quitHotkey, Hotkey.defaultQuit)
        XCTAssertEqual(preferences.toggleHotkey.displayString, "⌃⌥N")
        XCTAssertEqual(preferences.quitHotkey.displayString, "⌃⌥Q")
        XCTAssertFalse(preferences.hasOnboarded)
        XCTAssertFalse(preferences.launchAtLogin)
    }

    func testOnboardingAndLaunchAtLoginSurviveAcrossInstances() {
        preferences.hasOnboarded = true
        preferences.launchAtLogin = true

        let reader = Preferences(defaults: defaults, notificationCenter: NotificationCenter())
        XCTAssertTrue(reader.hasOnboarded)
        XCTAssertTrue(reader.launchAtLogin)
        XCTAssertEqual(defaults.bool(forKey: Preferences.Key.hasOnboarded), true)
        XCTAssertEqual(defaults.bool(forKey: Preferences.Key.launchAtLogin), true)
    }

    func testOnboardingAndLaunchAtLoginDoNotNotifyOnSameValue() {
        preferences.hasOnboarded = true
        preferences.launchAtLogin = true

        let recorder = ChangeRecorder()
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

        preferences.hasOnboarded = true
        preferences.launchAtLogin = true
        XCTAssertEqual(recorder.keys.count, 0)

        preferences.hasOnboarded = false
        preferences.launchAtLogin = false
        XCTAssertEqual(recorder.keys, [Preferences.Key.hasOnboarded, Preferences.Key.launchAtLogin])
    }

    func testValuesSurviveAcrossInstances() {
        preferences.hoverReveal = false
        preferences.hoverDelay = 0.4
        preferences.maxWidthRatio = 0.7
        preferences.toggleHotkey = Hotkey(keyCode: UInt32(kVK_ANSI_J), modifiers: [.control, .command])
        preferences.quitHotkey = Hotkey(keyCode: UInt32(kVK_F12), modifiers: [.option, .shift])

        let reader = Preferences(defaults: defaults, notificationCenter: NotificationCenter())
        XCTAssertFalse(reader.hoverReveal)
        XCTAssertEqual(reader.hoverDelay, 0.4, accuracy: 0.0001)
        XCTAssertEqual(reader.maxWidthRatio, 0.7, accuracy: 0.0001)
        XCTAssertEqual(reader.toggleHotkey, preferences.toggleHotkey)
        XCTAssertEqual(reader.quitHotkey, preferences.quitHotkey)
        XCTAssertEqual(reader.toggleHotkey.displayString, "⌃⌘J")
        XCTAssertEqual(reader.quitHotkey.displayString, "⌥⇧F12")
    }

    func testHoverDelayIsClampedAndStoredClamped() {
        preferences.hoverDelay = -1
        XCTAssertEqual(preferences.hoverDelay, 0, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.hoverDelay), 0, accuracy: 0.0001)

        preferences.hoverDelay = 6
        XCTAssertEqual(preferences.hoverDelay, 5, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.hoverDelay), 5, accuracy: 0.0001)

        preferences.hoverDelay = 3.5
        XCTAssertEqual(preferences.hoverDelay, 3.5, accuracy: 0.0001)
    }

    func testHoverDelayNonFiniteFallsBackToDefault() {
        XCTAssertEqual(Preferences.clampHoverDelay(.nan), 0, accuracy: 0.0001)
        XCTAssertEqual(Preferences.clampHoverDelay(.infinity), 0, accuracy: 0.0001)
        XCTAssertEqual(Preferences.clampHoverDelay(-.infinity), 0, accuracy: 0.0001)

        defaults.set(Double.nan, forKey: Preferences.Key.hoverDelay)
        XCTAssertEqual(preferences.hoverDelay, 0, accuracy: 0.0001)
    }

    func testHideDelayIsClampedAndPersisted() {
        preferences.hideDelay = -1
        XCTAssertEqual(preferences.hideDelay, 0, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.hideDelay), 0, accuracy: 0.0001)

        preferences.hideDelay = 6
        XCTAssertEqual(preferences.hideDelay, 5, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.hideDelay), 5, accuracy: 0.0001)

        preferences.hideDelay = 3.3
        let reader = Preferences(defaults: defaults, notificationCenter: NotificationCenter())
        XCTAssertEqual(reader.hideDelay, 3.3, accuracy: 0.0001)
        XCTAssertEqual(Preferences.clampHideDelay(.nan), 0, accuracy: 0.0001)
    }

    func testMaxWidthRatioIsClampedAndStoredClamped() {
        preferences.maxWidthRatio = -0.1
        XCTAssertEqual(preferences.maxWidthRatio, 0, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.maxWidthRatio), 0, accuracy: 0.0001)

        preferences.maxWidthRatio = 2
        XCTAssertEqual(preferences.maxWidthRatio, 0.9, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.maxWidthRatio), 0.9, accuracy: 0.0001)

        preferences.maxWidthRatio = 0.75
        XCTAssertEqual(preferences.maxWidthRatio, 0.75, accuracy: 0.0001)
    }

    func testMaxWidthRatioNonFiniteFallsBackToDefault() {
        XCTAssertEqual(Preferences.clampMaxWidthRatio(.nan), 0.8, accuracy: 0.0001)
        XCTAssertEqual(Preferences.clampMaxWidthRatio(.infinity), 0.8, accuracy: 0.0001)

        defaults.set(Double.infinity, forKey: Preferences.Key.maxWidthRatio)
        XCTAssertEqual(preferences.maxWidthRatio, 0.8, accuracy: 0.0001)
    }

    func testHotkeyIsPersistedAsJSONData() throws {
        let hotkey = Hotkey(keyCode: UInt32(kVK_ANSI_H), modifiers: [.control, .shift])
        preferences.toggleHotkey = hotkey

        let data = try XCTUnwrap(defaults.data(forKey: Preferences.Key.toggleHotkey))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object.count, 2)
        XCTAssertEqual((object["keyCode"] as? NSNumber)?.uint32Value, UInt32(kVK_ANSI_H))
        XCTAssertEqual(
            (object["modifiers"] as? NSNumber)?.uint32Value,
            UInt32(controlKey) | UInt32(shiftKey)
        )
        XCTAssertEqual(try JSONDecoder().decode(Hotkey.self, from: data), hotkey)
    }

    func testCorruptedHotkeyDataFallsBackToDefault() throws {
        defaults.set(Data("not json at all".utf8), forKey: Preferences.Key.toggleHotkey)
        XCTAssertEqual(preferences.toggleHotkey, Hotkey.defaultToggle)

        defaults.set(Data(#"{"keyCode":45}"#.utf8), forKey: Preferences.Key.quitHotkey)
        XCTAssertEqual(preferences.quitHotkey, Hotkey.defaultQuit)

        defaults.set(Data(#"{"keyCode":"N","modifiers":1}"#.utf8), forKey: Preferences.Key.toggleHotkey)
        XCTAssertEqual(preferences.toggleHotkey, Hotkey.defaultToggle)
    }

    func testNotificationsCarryKeyAndObject() throws {
        let recorder = ChangeRecorder()
        let token = center.addObserver(
            forName: Preferences.didChangeNotification,
            object: preferences,
            queue: nil
        ) { notification in
            if let key = notification.userInfo?[Preferences.ChangeKey.key] as? String {
                recorder.keys.append(key)
            }
            if let object = notification.object as? Preferences {
                recorder.objects.append(object)
            }
        }
        defer { center.removeObserver(token) }

        preferences.hoverReveal = false
        XCTAssertEqual(recorder.keys, [Preferences.Key.hoverReveal])
        XCTAssertEqual(recorder.objects.count, 1)
        XCTAssertTrue(recorder.objects.first === preferences)

        preferences.hoverDelay = 0.5
        XCTAssertEqual(recorder.keys.last, Preferences.Key.hoverDelay)

        preferences.maxWidthRatio = 0.7
        XCTAssertEqual(recorder.keys.last, Preferences.Key.maxWidthRatio)

        preferences.toggleHotkey = Hotkey(keyCode: UInt32(kVK_ANSI_J), modifiers: [.control])
        XCTAssertEqual(recorder.keys.last, Preferences.Key.toggleHotkey)

        preferences.quitHotkey = Hotkey(keyCode: UInt32(kVK_ANSI_K), modifiers: [.control])
        XCTAssertEqual(recorder.keys.last, Preferences.Key.quitHotkey)

        XCTAssertEqual(recorder.keys.count, 5)
        XCTAssertTrue(recorder.objects.allSatisfy { $0 === preferences })
        XCTAssertEqual(Preferences.ChangeKey.key, "key")
    }

    func testSameValueDoesNotWriteOrNotify() throws {
        preferences.hoverReveal = false

        let recorder = ChangeRecorder()
        let token = center.addObserver(
            forName: Preferences.didChangeNotification,
            object: preferences,
            queue: nil
        ) { _ in recorder.keys.append(Preferences.Key.hoverReveal) }
        defer { center.removeObserver(token) }

        // 同值重复设置：不写、不发通知。
        preferences.hoverReveal = false
        preferences.hoverDelay = 0
        preferences.maxWidthRatio = 0.8
        preferences.toggleHotkey = Hotkey.defaultToggle
        preferences.quitHotkey = Hotkey.defaultQuit
        XCTAssertEqual(recorder.keys.count, 0)

        // 钳制后的值与当前有效值相同，也不算变化。
        preferences.hoverDelay = -1
        XCTAssertEqual(preferences.hoverDelay, 0, accuracy: 0.0001)
        preferences.hoverDelay = 0
        XCTAssertEqual(recorder.keys.count, 0, "钳制到当前值 0 不应发通知")
        preferences.hoverDelay = 0.06
        XCTAssertEqual(recorder.keys.count, 1)

        // 写进去的是钳制后的值。
        XCTAssertEqual(defaults.double(forKey: Preferences.Key.hoverDelay), 0.06, accuracy: 0.0001)
    }
}

/// 测试用通知收集器：闭包里只读捕获实例、改它的属性，避免可变捕获变量在并发检查下报警。
private final class ChangeRecorder {
    var keys: [String] = []
    var objects: [Preferences] = []
}