import Foundation
import SwiftUI

/// 设置页的数值输入：只做「显示值 ↔ 文本」的解析与钳制，滑块不再使用。
///
/// 输入框宽度固定，单位跟在右边；范围只在解析与钳制时使用，不常驻界面。
/// 解析失败或越界时回填当前有效值：偏好永远只由 `Preferences` 的 setter 钳制。
enum NumericSetting {
    /// 越界方向，决定提示里说「最多」还是「最少」。
    enum Bound: Equatable {
        case lower
        case upper
    }

    /// 一次输入相对有效值域的结果。
    enum Outcome: Equatable {
        case exact(Double)
        case clamped(value: Double, bound: Bound)
        case invalid
    }

    /// 把用户输入判成「合法 / 被钳制 / 非法」，是 `parse` 的事实来源。
    /// - Parameters:
    ///   - raw: 文本，可带 `%`、`秒`、`s` 或逗号小数点。
    ///   - range: 偏好的有效值域。
    ///   - scale: 显示单位到偏好单位的换算，例如百分比 86 → 0.86 用 0.01。
    static func outcome(_ raw: String, range: ClosedRange<Double>, scale: Double = 1) -> Outcome {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for token in ["%", "％", "秒", "s", "S"] {
            text = text.replacingOccurrences(of: token, with: "")
        }
        text = text.replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let number = Double(text), number.isFinite else { return .invalid }
        let value = number * scale
        guard value.isFinite else { return .invalid }
        if value < range.lowerBound {
            return .clamped(value: range.lowerBound, bound: .lower)
        }
        if value > range.upperBound {
            return .clamped(value: range.upperBound, bound: .upper)
        }
        return .exact(value)
    }

    /// 把用户输入解析成偏好的真实值；越界钳到边界，非法返回 nil。
    static func parse(_ raw: String, range: ClosedRange<Double>, scale: Double = 1) -> Double? {
        switch outcome(raw, range: range, scale: scale) {
        case let .exact(value):
            return value
        case let .clamped(value, _):
            return value
        case .invalid:
            return nil
        }
    }

    /// 纠错时给用户看的一句话；合法输入不提示。
    /// 数字都走本字段的 `format`，百分比再补 `%`，避免把 0.9 写成偏好内部值。
    static func correctionNote(
        for outcome: Outcome,
        current: Double,
        range: ClosedRange<Double>,
        scale: Double = 1,
        digits: Int,
        unit: String
    ) -> String? {
        switch outcome {
        case .exact:
            return nil
        case let .clamped(value, bound):
            let saved = display(value, scale: scale, digits: digits, unit: unit)
            let limit = compactBound(
                bound == .lower ? range.lowerBound : range.upperBound,
                scale: scale,
                digits: digits,
                unit: unit
            )
            let prefix = bound == .upper ? "最多" : "最少"
            return "\(prefix) \(limit)，已按 \(saved) 保存"
        case .invalid:
            let kept = display(current, scale: scale, digits: digits, unit: unit)
            let low = compactBound(range.lowerBound, scale: scale, digits: digits, unit: "")
            let high = compactBound(range.upperBound, scale: scale, digits: digits, unit: "")
            return "请输入 \(low)–\(high) 之间的数字，已保留 \(kept)"
        }
    }

    /// 偏好值 → 输入框文本。
    static func format(_ value: Double, scale: Double = 1, digits: Int) -> String {
        String(format: "%.\(digits)f", value / scale)
    }

    /// 已保存的值：沿用字段的小数位，百分比带上 `%`；秒数只给数字，单位在句尾语境外。
    private static func display(_ value: Double, scale: Double, digits: Int, unit: String) -> String {
        let text = format(value, scale: scale, digits: digits)
        return unit == "%" ? "\(text)%" : text
    }

    /// 边界文案：去掉无意义的尾零，百分比带 `%`，其余单位前留一个空格。
    private static func compactBound(_ value: Double, scale: Double, digits: Int, unit: String) -> String {
        var text = format(value, scale: scale, digits: digits)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        guard !unit.isEmpty else { return text }
        return unit == "%" ? "\(text)%" : "\(text) \(unit)"
    }
}

/// 一个窄输入框 + 单位；回车或失焦提交。纠错提示挂在字段自己下面，不改设置页骨架。
struct NumericSettingField: View {
    let unit: String
    let digits: Int
    let scale: Double
    let range: ClosedRange<Double>
    let value: Double
    let onCommit: (Double) -> Void

    @State private var draft: String
    @State private var lastCommitted: String
    @State private var note: String?
    @FocusState private var focused: Bool

    init(
        unit: String,
        digits: Int,
        scale: Double = 1,
        range: ClosedRange<Double>,
        value: Double,
        onCommit: @escaping (Double) -> Void
    ) {
        self.unit = unit
        self.digits = digits
        self.scale = scale
        self.range = range
        self.value = value
        self.onCommit = onCommit
        let text = NumericSetting.format(value, scale: scale, digits: digits)
        _draft = State(initialValue: text)
        _lastCommitted = State(initialValue: text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField("", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 64)
                    .focused($focused)
                    .onSubmit(commit)
                    .onChange(of: focused) { _, isFocused in
                        if isFocused {
                            note = nil
                        } else {
                            commit()
                        }
                    }
                Text(unit)
                    .foregroundStyle(.secondary)
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 280, alignment: .leading)
            }
        }
        .onChange(of: draft) { _, next in
            // 只清用户新敲的字；提交后的规范化回填不算一次新输入。
            if next != lastCommitted {
                note = nil
            }
        }
        .onChange(of: value) { _, next in
            // 外部改偏好（重置、另一窗口）时回填；正在输入时不打断光标。
            if !focused {
                let text = NumericSetting.format(next, scale: scale, digits: digits)
                draft = text
                lastCommitted = text
            }
        }
    }

    private func commit() {
        // 没有新输入（例如提示刚出现又失焦）就保留提示，不重复提交。
        guard draft != lastCommitted else { return }
        let outcome = NumericSetting.outcome(draft, range: range, scale: scale)
        switch outcome {
        case let .exact(parsed), let .clamped(parsed, _):
            onCommit(parsed)
            note = NumericSetting.correctionNote(
                for: outcome,
                current: parsed,
                range: range,
                scale: scale,
                digits: digits,
                unit: unit
            )
        case .invalid:
            note = NumericSetting.correctionNote(
                for: outcome,
                current: value,
                range: range,
                scale: scale,
                digits: digits,
                unit: unit
            )
        }
        // 用钳制后的真实值回填，避免输入 99 后框里还留着 99。
        let committed = NumericSetting.parse(draft, range: range, scale: scale) ?? value
        let text = NumericSetting.format(committed, scale: scale, digits: digits)
        draft = text
        lastCommitted = text
    }
}
