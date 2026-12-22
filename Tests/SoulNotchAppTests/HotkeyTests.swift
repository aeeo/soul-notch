import Carbon.HIToolbox
import XCTest

@testable import SoulNotchApp

final class HotkeyTests: XCTestCase {
    func testDefaultHotkeysDisplayAsControlOption() {
        XCTAssertEqual(Hotkey.defaultToggle.displayString, "⌃⌥N")
        XCTAssertEqual(Hotkey.defaultQuit.displayString, "⌃⌥Q")
        XCTAssertEqual(Hotkey.defaultToggle.keyName, "N")
        XCTAssertEqual(Hotkey.defaultQuit.keyName, "Q")
    }

    func testModifierOrderIsControlOptionShiftCommand() {
        let all = Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.command, .shift, .option, .control])
        XCTAssertEqual(all.displayString, "⌃⌥⇧⌘N")

        let partial = Hotkey(keyCode: UInt32(kVK_ANSI_K), modifiers: [.shift, .option])
        XCTAssertEqual(partial.displayString, "⌥⇧K")

        let commandOnly = Hotkey(keyCode: UInt32(kVK_ANSI_K), modifiers: [.command])
        XCTAssertEqual(commandOnly.displayString, "⌘K")
    }

    func testLettersDigitsAndSpaceHaveNames() {
        let expectations: [(Int, String)] = [
            (kVK_ANSI_A, "A"),
            (kVK_ANSI_M, "M"),
            (kVK_ANSI_Z, "Z"),
            (kVK_ANSI_0, "0"),
            (kVK_ANSI_7, "7"),
            (kVK_ANSI_9, "9"),
            (kVK_Space, "Space"),
        ]
        for (keyCode, name) in expectations {
            let hotkey = Hotkey(keyCode: UInt32(keyCode), modifiers: [.control])
            XCTAssertEqual(hotkey.keyName, name, "keyCode \(keyCode)")
        }
    }

    func testNamedKeysAndPunctuationHaveNames() {
        let expectations: [(Int, String)] = [
            (kVK_LeftArrow, "←"),
            (kVK_RightArrow, "→"),
            (kVK_UpArrow, "↑"),
            (kVK_DownArrow, "↓"),
            (kVK_Return, "↩"),
            (kVK_Tab, "⇥"),
            (kVK_Escape, "⎋"),
            (kVK_Delete, "⌫"),
            (kVK_ForwardDelete, "⌦"),
            (kVK_Home, "↖"),
            (kVK_End, "↘"),
            (kVK_PageUp, "⇞"),
            (kVK_PageDown, "⇟"),
            (kVK_ANSI_Minus, "-"),
            (kVK_ANSI_Equal, "="),
            (kVK_ANSI_LeftBracket, "["),
            (kVK_ANSI_RightBracket, "]"),
            (kVK_ANSI_Semicolon, ";"),
            (kVK_ANSI_Quote, "'"),
            (kVK_ANSI_Comma, ","),
            (kVK_ANSI_Period, "."),
            (kVK_ANSI_Slash, "/"),
            (kVK_ANSI_Backslash, "\\"),
            (kVK_ANSI_Grave, "`"),
        ]
        for (keyCode, name) in expectations {
            let hotkey = Hotkey(keyCode: UInt32(keyCode), modifiers: [.control])
            XCTAssertEqual(hotkey.keyName, name, "keyCode \(keyCode)")
        }
    }

    func testFunctionKeysAreNamed() {
        XCTAssertEqual(Hotkey(keyCode: UInt32(kVK_F1), modifiers: [.control]).keyName, "F1")
        XCTAssertEqual(Hotkey(keyCode: UInt32(kVK_F6), modifiers: [.control]).keyName, "F6")
        XCTAssertEqual(Hotkey(keyCode: UInt32(kVK_F12), modifiers: [.control]).keyName, "F12")
    }

    func testUnknownKeyCodeFallsBackToNonEmptyName() {
        let unknown = Hotkey(keyCode: 200, modifiers: [.control])
        XCTAssertEqual(unknown.keyName, "Key200")
        XCTAssertFalse(unknown.keyName.isEmpty)
        XCTAssertFalse(unknown.displayString.isEmpty)
        XCTAssertEqual(unknown.displayString, "⌃Key200")
    }

    func testUsableRequiresModifierAndSkipsModifierKeys() {
        XCTAssertFalse(Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: []).isUsable)
        XCTAssertFalse(Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.shift]).isUsable)
        XCTAssertTrue(Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.control]).isUsable)
        XCTAssertTrue(Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.option]).isUsable)
        XCTAssertTrue(Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.command]).isUsable)

        // 54…63 是修饰键本身的键码：单独按修饰键不能当全局快捷键。
        XCTAssertFalse(Hotkey(keyCode: UInt32(kVK_Option), modifiers: [.control]).isUsable)
        XCTAssertTrue(Hotkey(keyCode: UInt32(kVK_F1), modifiers: [.control]).isUsable)
    }

    func testCarbonModifiersMatchOptionSetBits() {
        XCTAssertEqual(
            Hotkey.defaultToggle.carbonModifiers,
            UInt32(controlKey) | UInt32(optionKey)
        )
        XCTAssertEqual(Hotkey.defaultToggle.modifiers.rawValue, Hotkey.defaultToggle.carbonModifiers)

        let bits = HotkeyModifiers(rawValue: UInt32(cmdKey) | UInt32(shiftKey))
        XCTAssertTrue(bits.contains(.command))
        XCTAssertTrue(bits.contains(.shift))
        XCTAssertFalse(bits.contains(.option))
        XCTAssertFalse(bits.contains(.control))

        // 无修饰键的默认集合为空；required 只认 ⌃⌥⌘，⇧ 单独不算可用。
        XCTAssertTrue(HotkeyModifiers.required.isDisjoint(with: HotkeyModifiers(rawValue: UInt32(shiftKey))))
        XCTAssertTrue(HotkeyModifiers.required.contains(.control))
        XCTAssertTrue(HotkeyModifiers.required.contains(.option))
        XCTAssertTrue(HotkeyModifiers.required.contains(.command))
        XCTAssertFalse(HotkeyModifiers.required.contains(.shift))
    }

    func testCodableRoundTripKeepsKeyAndModifiers() throws {
        let hotkey = Hotkey(keyCode: UInt32(kVK_Space), modifiers: [.control, .shift, .command])
        let data = try JSONEncoder().encode(hotkey)
        let decoded = try JSONDecoder().decode(Hotkey.self, from: data)
        XCTAssertEqual(decoded, hotkey)
        XCTAssertEqual(decoded.keyCode, UInt32(kVK_Space))
        XCTAssertEqual(decoded.modifiers, [.control, .shift, .command])
    }

    func testCodableEncodesFlatFields() throws {
        let data = try JSONEncoder().encode(Hotkey.defaultToggle)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object.count, 2)
        XCTAssertEqual((object["keyCode"] as? NSNumber)?.uint32Value, UInt32(kVK_ANSI_N))
        XCTAssertEqual(
            (object["modifiers"] as? NSNumber)?.uint32Value,
            UInt32(controlKey) | UInt32(optionKey)
        )
    }

    func testCodableRejectsMissingFields() {
        let partial = Data(#"{"keyCode":45}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(Hotkey.self, from: partial))
    }

    func testEqualityAndHashingFollowValue() {
        let a = Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.control, .option])
        let b = Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.option, .control])
        let c = Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.control])
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.hashValue, b.hashValue)
        XCTAssertNotEqual(a, c)
    }
}