import AppKit
import Carbon.HIToolbox
import XCTest

@testable import SoulNotchApp

/// 录制状态机的纯逻辑测试：不建窗口、不合成 NSEvent、不碰 Carbon。
final class HotkeyRecorderTests: XCTestCase {
    func testControlOptionSpaceMapsToHotkey() {
        var session = HotkeyRecordingSession()
        session.begin()

        let outcome = session.handle(
            keyCode: UInt16(kVK_Space),
            modifiers: HotkeyModifiers(eventFlags: [.control, .option])
        )
        XCTAssertEqual(
            outcome,
            .recorded(Hotkey(keyCode: UInt32(kVK_Space), modifiers: [.control, .option]))
        )

        guard case .recorded(let hotkey) = outcome else {
            return XCTFail("⌃⌥Space 应被接受")
        }
        XCTAssertEqual(hotkey.displayString, "⌃⌥Space")
        XCTAssertEqual(hotkey.carbonModifiers, UInt32(controlKey) | UInt32(optionKey))
        // 录制态仍在：是否结束录制由提交结果决定。
        XCTAssertEqual(session.phase, .recording)
    }

    func testEventFlagsMapToCarbonModifiersAndStripExtras() {
        let flags: NSEvent.ModifierFlags = [.control, .option, .shift, .command, .capsLock, .numericPad]
        XCTAssertEqual(
            HotkeyModifiers(eventFlags: flags),
            [.control, .option, .shift, .command]
        )
        XCTAssertEqual(HotkeyModifiers(eventFlags: []), [])
        XCTAssertEqual(HotkeyModifiers(eventFlags: [.function]), [])
    }

    func testRejectsMissingOrShiftOnlyModifierButStaysRecording() {
        var session = HotkeyRecordingSession()
        session.begin()

        let noModifiers = session.handle(keyCode: UInt16(kVK_ANSI_N), modifiers: [])
        XCTAssertEqual(noModifiers, .rejected("快捷键至少要含 ⌃、⌥ 或 ⌘ 之一。"))
        XCTAssertEqual(session.phase, .recording)
        XCTAssertEqual(session.message, "快捷键至少要含 ⌃、⌥ 或 ⌘ 之一。")

        let shiftOnly = session.handle(keyCode: UInt16(kVK_ANSI_N), modifiers: [.shift])
        XCTAssertEqual(shiftOnly, .rejected("快捷键至少要含 ⌃、⌥ 或 ⌘ 之一。"))
        XCTAssertEqual(session.phase, .recording)

        // 提示之后按一个合法组合仍能继续，不困在错误态。
        let valid = session.handle(keyCode: UInt16(kVK_Space), modifiers: [.command])
        XCTAssertEqual(valid, .recorded(Hotkey(keyCode: UInt32(kVK_Space), modifiers: [.command])))
        XCTAssertEqual(session.phase, .recording)
    }

    func testEscapeCancelsAndLeavesPreferencesUntouched() throws {
        let suiteName = TemporaryDefaults.hotkeyRecorder
        let defaults = TemporaryDefaults.makeSuite(suiteName)
        defer { TemporaryDefaults.cleanUp(defaults, named: suiteName) }

        let preferences = Preferences(defaults: defaults, notificationCenter: NotificationCenter())
        let beforeToggle = preferences.toggleHotkey
        let beforeQuit = preferences.quitHotkey

        var session = HotkeyRecordingSession()
        session.begin()

        let outcome = session.handle(keyCode: UInt16(kVK_Escape), modifiers: [.control])
        XCTAssertEqual(outcome, .cancelled)
        XCTAssertEqual(session.phase, .idle)
        XCTAssertNil(session.message)

        // Esc 只结束录制：偏好与持久层都不变。
        XCTAssertEqual(preferences.toggleHotkey, beforeToggle)
        XCTAssertEqual(preferences.quitHotkey, beforeQuit)
        XCTAssertNil(defaults.data(forKey: Preferences.Key.toggleHotkey))
        XCTAssertNil(defaults.data(forKey: Preferences.Key.quitHotkey))
    }

    func testModifierKeysAndIdleStateAreIgnored() {
        var session = HotkeyRecordingSession()

        // 空闲时任何键都不处理。
        XCTAssertEqual(
            session.handle(keyCode: UInt16(kVK_Space), modifiers: [.control]),
            .ignored
        )
        XCTAssertEqual(session.phase, .idle)

        session.begin()
        // 54…63（⇧⌃⌥⌘ 等）只在 flagsChanged 里出现，录制时直接忽略且不报错。
        XCTAssertEqual(
            session.handle(keyCode: UInt16(kVK_Option), modifiers: [.option]),
            .ignored
        )
        XCTAssertEqual(
            session.handle(keyCode: UInt16(kVK_Command), modifiers: [.command]),
            .ignored
        )
        XCTAssertEqual(session.phase, .recording)
        XCTAssertNil(session.message)

        // show 只换提示，不改变录制态；finish 回空闲并清提示。
        session.show(message: "提示")
        XCTAssertEqual(session.message, "提示")
        XCTAssertEqual(session.phase, .recording)
        session.finish()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertNil(session.message)
    }

    func testBeginClearsPreviousMessage() {
        var session = HotkeyRecordingSession()
        session.begin()
        _ = session.handle(keyCode: UInt16(kVK_ANSI_N), modifiers: [])
        XCTAssertNotNil(session.message)

        session.begin()
        XCTAssertEqual(session.phase, .recording)
        XCTAssertNil(session.message)
    }
}
