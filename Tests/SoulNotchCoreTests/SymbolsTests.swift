import XCTest

@testable import SoulNotchCore

final class SymbolsTests: XCTestCase {
    func testKnownSystemItemsMapToSymbols() {
        XCTAssertEqual(ItemSymbol.lookup("Wi-Fi"), "wifi")
        XCTAssertEqual(ItemSymbol.lookup("电池"), "battery.100")
        XCTAssertEqual(ItemSymbol.lookup("蓝牙"), "bluetooth")
        XCTAssertEqual(ItemSymbol.lookup("时钟"), "clock")
        XCTAssertEqual(ItemSymbol.lookup("屏幕镜像"), "rectangle.on.rectangle")
    }

    func testLongestKeywordWins() {
        // 「低电量模式」包含「电池」之外的关键词，必须优先命中更具体的符号。
        XCTAssertEqual(ItemSymbol.lookup("低电量模式"), "battery.25")
    }

    func testUnknownTextHasNoSymbol() {
        XCTAssertNil(ItemSymbol.lookup("ToDesk"))
        XCTAssertNil(ItemSymbol.lookup(""))
    }

    func testThirdPartyItemsGetNoSymbol() {
        let thirdParty = RawItem(
            pid: 9,
            appName: "ToDesk",
            bundleID: "com.todesk.todesk",
            title: "",
            detail: "ToDesk",
            frameAX: nil,
            actions: ["AXPress"],
            order: 0
        )
        XCTAssertNil(ItemSymbol.symbol(for: thirdParty))
    }

    func testSystemItemUsesDetailDescription() {
        let systemItem = RawItem(
            pid: 400,
            appName: "Control Center",
            bundleID: "com.apple.controlcenter",
            title: "",
            detail: "显示器",
            frameAX: nil,
            actions: ["AXPress"],
            order: 3
        )
        XCTAssertEqual(ItemSymbol.symbol(for: systemItem), "display")
    }

    func testGenericControlCenterUsesSwitchSymbol() {
        let placeholder = RawItem(
            pid: 400,
            appName: "控制中心",
            bundleID: "com.apple.controlcenter",
            title: "",
            detail: "",
            frameAX: nil,
            actions: ["AXPress"],
            order: 7
        )
        XCTAssertEqual(ItemSymbol.symbol(for: placeholder), "switch.2")
    }

    func testFallbackSymbolForManufacturedStates() {
        XCTAssertEqual(ItemSymbol.fallbackSymbol(state: .noFrame), "questionmark.square.dashed")
    }
}