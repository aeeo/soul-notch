import XCTest

@testable import SoulNotchApp

/// 设置页数值输入：单位、范围与钳制的纯函数；不建窗口。
final class NumericSettingTests: XCTestCase {
    func testParsesPlainNumberAndUnitSuffix() {
        let range = Preferences.hoverDelayRange
        XCTAssertEqual(NumericSetting.parse("0.2", range: range) ?? -1, 0.2, accuracy: 0.0001)
        XCTAssertEqual(NumericSetting.parse(" 0.2s ", range: range) ?? -1, 0.2, accuracy: 0.0001)
        XCTAssertEqual(NumericSetting.parse("0,25", range: range) ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(NumericSetting.parse("0.25 秒", range: range) ?? -1, 0.25, accuracy: 0.0001)
    }

    func testClampsOutOfRangeAndRejectsGarbage() {
        let range = Preferences.hoverDelayRange
        XCTAssertEqual(NumericSetting.parse("9", range: range) ?? -1, range.upperBound, accuracy: 0.0001)
        XCTAssertEqual(NumericSetting.parse("-2", range: range) ?? -1, range.lowerBound, accuracy: 0.0001)
        XCTAssertNil(NumericSetting.parse("", range: range))
        XCTAssertNil(NumericSetting.parse("abc", range: range))
        XCTAssertNil(NumericSetting.parse("0.2.3", range: range))
    }

    func testPercentScaleRoundTrip() {
        let range = Preferences.maxWidthRatioRange
        XCTAssertEqual(NumericSetting.parse("86%", range: range, scale: 0.01) ?? 0, 0.86, accuracy: 0.0001)
        XCTAssertEqual(NumericSetting.parse("120", range: range, scale: 0.01) ?? -1, range.upperBound, accuracy: 0.0001)
        XCTAssertEqual(NumericSetting.parse("-5", range: range, scale: 0.01) ?? -1, range.lowerBound, accuracy: 0.0001)
        XCTAssertEqual(NumericSetting.format(0.86, scale: 0.01, digits: 0), "86")
        XCTAssertEqual(NumericSetting.format(0.8, digits: 2), "0.80")
    }

    func testOutcomeKeepsExactClampedAndInvalidApart() {
        let range = Preferences.hoverDelayRange
        XCTAssertEqual(NumericSetting.outcome("3", range: range), .exact(3))
        XCTAssertEqual(NumericSetting.outcome("9", range: range), .clamped(value: 5, bound: .upper))
        XCTAssertEqual(NumericSetting.outcome("-1", range: range), .clamped(value: 0, bound: .lower))
        XCTAssertEqual(NumericSetting.outcome("abc", range: range), .invalid)
        XCTAssertEqual(NumericSetting.outcome("", range: range), .invalid)
    }

    func testUpperClampNoteSaysLimitAndSavedValue() {
        let range = Preferences.hoverDelayRange
        let outcome = NumericSetting.outcome("9", range: range)
        let note = NumericSetting.correctionNote(
            for: outcome,
            current: 5,
            range: range,
            digits: 2,
            unit: "秒"
        )
        XCTAssertEqual(note, "最多 5 秒，已按 5.00 保存")
    }

    func testLowerClampNoteAndInvalidNoteKeepCurrentValue() {
        let range = Preferences.hoverDelayRange
        let lower = NumericSetting.correctionNote(
            for: NumericSetting.outcome("-1", range: range),
            current: 0,
            range: range,
            digits: 2,
            unit: "秒"
        )
        XCTAssertEqual(lower, "最少 0 秒，已按 0.00 保存")

        let invalid = NumericSetting.correctionNote(
            for: NumericSetting.outcome("abc", range: range),
            current: 1.25,
            range: range,
            digits: 2,
            unit: "秒"
        )
        XCTAssertEqual(invalid, "请输入 0–5 之间的数字，已保留 1.25")
    }

    func testPercentNoteUsesPercentTextNotPreferenceValue() {
        let range = Preferences.maxWidthRatioRange
        let upper = NumericSetting.outcome("120", range: range, scale: 0.01)
        XCTAssertEqual(upper, .clamped(value: 0.9, bound: .upper))
        XCTAssertEqual(
            NumericSetting.correctionNote(
                for: upper,
                current: 0.9,
                range: range,
                scale: 0.01,
                digits: 0,
                unit: "%"
            ),
            "最多 90%，已按 90% 保存"
        )
    }

    func testExactInputHasNoNote() {
        let range = Preferences.maxWidthRatioRange
        XCTAssertEqual(NumericSetting.outcome("50", range: range, scale: 0.01), .exact(0.5))
        XCTAssertNil(
            NumericSetting.correctionNote(
                for: .exact(0.5),
                current: 0.5,
                range: range,
                scale: 0.01,
                digits: 0,
                unit: "%"
            )
        )
    }
}
