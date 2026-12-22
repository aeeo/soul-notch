import Carbon.HIToolbox
import XCTest

@testable import SoulNotchApp

/// 录制协调器测试：用假注册中心 + 固定 UserDefaults suite。
/// 假实现不触达 `HotkeyCenter.shared`，测试进程不会 InstallEventHandler。
final class HotkeyCoordinatorTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var preferences: Preferences!
    private var center: FakeHotkeyCenter!
    private var coordinator: HotkeyCoordinator!

    override func setUp() {
        super.setUp()
        suiteName = TemporaryDefaults.hotkeyCoordinator
        defaults = TemporaryDefaults.makeSuite(suiteName)
        preferences = Preferences(defaults: defaults, notificationCenter: NotificationCenter())
        center = FakeHotkeyCenter()
        coordinator = HotkeyCoordinator(center: center, preferences: preferences)
    }

    override func tearDown() {
        coordinator = nil
        center = nil
        TemporaryDefaults.cleanUp(defaults, named: suiteName)
        defaults = nil
        preferences = nil
        super.tearDown()
    }

    func testApplyIsSkippedWhileRecording() {
        // 没有录制时正常注册两枚默认组合。
        XCTAssertEqual(coordinator.apply(), [])
        XCTAssertEqual(center.registeredHotkeys, [Hotkey.defaultToggle, Hotkey.defaultQuit])

        // 录制中：apply 必须让路，不能把旧组合又注册回去。
        coordinator.beginRecording()
        XCTAssertTrue(center.isRecording)
        XCTAssertTrue(center.registeredHotkeys.isEmpty)

        XCTAssertEqual(coordinator.apply(), [])
        XCTAssertTrue(center.registeredHotkeys.isEmpty)
        XCTAssertTrue(center.isRecording)
    }

    func testConflictKeepsOldPreferencesAndRestoresOldRegistrations() {
        let oldToggle = preferences.toggleHotkey
        let oldQuit = preferences.quitHotkey
        center.probeResult = .unavailable(-9868)

        coordinator.beginRecording()
        let candidate = Hotkey(keyCode: UInt32(kVK_ANSI_H), modifiers: [.control, .option])
        let result = coordinator.commit(candidate, for: .toggle)

        guard case .conflict(let message) = result else {
            return XCTFail("注册冲突应返回 .conflict，实际 \(result)")
        }
        XCTAssertTrue(message.contains("-9868"), "冲突原因要写进提示：\(message)")
        XCTAssertTrue(message.contains("已保留原快捷键"), "冲突提示要说明保留旧组合：\(message)")

        XCTAssertFalse(center.isRecording)
        XCTAssertEqual(preferences.toggleHotkey, oldToggle)
        XCTAssertEqual(preferences.quitHotkey, oldQuit)
        XCTAssertEqual(center.registeredHotkeys, [oldToggle, oldQuit])
        XCTAssertFalse(center.registeredHotkeys.contains(candidate))
    }

    func testSuccessfulCommitWritesPreferenceAndRegistersNewCombination() {
        let candidate = Hotkey(keyCode: UInt32(kVK_Space), modifiers: [.control, .option])
        let oldToggle = preferences.toggleHotkey

        coordinator.beginRecording()
        let result = coordinator.commit(candidate, for: .toggle)

        XCTAssertEqual(result, .applied(candidate))
        XCTAssertFalse(center.isRecording)
        XCTAssertEqual(preferences.toggleHotkey, candidate)
        XCTAssertEqual(preferences.quitHotkey, Hotkey.defaultQuit)
        XCTAssertEqual(center.registeredHotkeys, [candidate, Hotkey.defaultQuit])
        XCTAssertFalse(center.registeredHotkeys.contains(oldToggle))
    }

    func testCancelRecordingRestoresPreferencesWithoutWriting() {
        coordinator.beginRecording()
        let problems = coordinator.cancelRecording()

        XCTAssertEqual(problems, [])
        XCTAssertFalse(center.isRecording)
        XCTAssertEqual(preferences.toggleHotkey, Hotkey.defaultToggle)
        XCTAssertEqual(preferences.quitHotkey, Hotkey.defaultQuit)
        XCTAssertEqual(center.registeredHotkeys, [Hotkey.defaultToggle, Hotkey.defaultQuit])
        XCTAssertNil(defaults.data(forKey: Preferences.Key.toggleHotkey))
        XCTAssertNil(defaults.data(forKey: Preferences.Key.quitHotkey))
    }

    func testCommitRejectsDuplicateOfOtherHotkeyWithoutEndingRecording() {
        coordinator.beginRecording()
        let duplicate = preferences.quitHotkey
        let result = coordinator.commit(duplicate, for: .toggle)

        guard case .rejected(let message) = result else {
            return XCTFail("与另一枚相同应返回 .rejected，实际 \(result)")
        }
        XCTAssertTrue(message.contains(duplicate.displayString), message)
        XCTAssertTrue(center.isRecording, "拒绝后仍在录制，等用户换组合")
        XCTAssertTrue(center.registeredHotkeys.isEmpty)
    }
}

/// 假的注册中心：只记录状态，不碰 Carbon、不碰窗口。
private final class FakeHotkeyCenter: HotkeyRegistering {
    private(set) var isRecording = false
    private(set) var registeredHotkeys: Set<Hotkey> = []
    var probeResult: HotkeyRegistration = .registered

    func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        unregisterAll()
    }

    func endRecording() {
        isRecording = false
    }

    func register(_ hotkey: Hotkey, action: @escaping () -> Void) -> HotkeyRegistration {
        guard hotkey.isUsable else { return .invalid }
        guard !registeredHotkeys.contains(hotkey) else { return .duplicate }
        registeredHotkeys.insert(hotkey)
        return .registered
    }

    func unregisterAll() {
        registeredHotkeys.removeAll()
    }

    func probe(_ hotkey: Hotkey) -> HotkeyRegistration {
        hotkey.isUsable ? probeResult : .invalid
    }
}
