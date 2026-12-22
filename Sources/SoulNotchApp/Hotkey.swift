import Carbon.HIToolbox
import Foundation

/// 全局快捷键的修饰键集合：直接存 Carbon 的修饰位，注册时原样交给 `RegisterEventHotKey`。
struct HotkeyModifiers: OptionSet, Hashable, Sendable {
    let rawValue: UInt32

    init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    static let control = HotkeyModifiers(rawValue: UInt32(controlKey))
    static let option = HotkeyModifiers(rawValue: UInt32(optionKey))
    static let shift = HotkeyModifiers(rawValue: UInt32(shiftKey))
    static let command = HotkeyModifiers(rawValue: UInt32(cmdKey))

    /// 可用快捷键至少要含这三者之一：只有 ⇧ 或干脆没有修饰键的组合会抢走普通输入。
    static let required: HotkeyModifiers = [.control, .option, .command]
}

/// 一个全局快捷键：Carbon 虚拟键码 + Carbon 修饰位。
/// 值类型，可持久化（编码成扁平的 `{"keyCode":..,"modifiers":..}`），也承担界面上的展示。
struct Hotkey: Equatable, Hashable, Sendable, Codable {
    var keyCode: UInt32
    var modifiers: HotkeyModifiers

    static let defaultToggle = Hotkey(keyCode: UInt32(kVK_ANSI_N), modifiers: [.control, .option])
    static let defaultQuit = Hotkey(keyCode: UInt32(kVK_ANSI_Q), modifiers: [.control, .option])

    /// 交给 `RegisterEventHotKey` 的修饰位，与 Codable 里存的是同一个值。
    var carbonModifiers: UInt32 { modifiers.rawValue }

    /// 能不能当全局快捷键：至少含 ⌃/⌥/⌘ 之一，且键码不是修饰键本身（54…63）。
    var isUsable: Bool {
        !modifiers.isDisjoint(with: .required) && !(54...63).contains(keyCode)
    }

    /// 键名：字母/数字/空格/方向键/功能键/常见标点，未映射的键码退化成 `Key<code>`，永不为空。
    var keyName: String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Escape: return "⎋"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Grave: return "`"
        default: return "Key\(keyCode)"
        }
    }

    /// 界面上的一行：⌃⌥⇧⌘ 按 control → option → shift → command 的顺序，后接键名。
    var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + keyName
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case keyCode
        case modifiers
    }

    init(keyCode: UInt32, modifiers: HotkeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try container.decode(UInt32.self, forKey: .keyCode)
        modifiers = HotkeyModifiers(rawValue: try container.decode(UInt32.self, forKey: .modifiers))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keyCode, forKey: .keyCode)
        try container.encode(modifiers.rawValue, forKey: .modifiers)
    }
}