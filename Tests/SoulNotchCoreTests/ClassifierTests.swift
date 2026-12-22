import CoreGraphics
import XCTest

@testable import SoulNotchCore

final class ClassifierTests: XCTestCase {
    private let space = AXSpace(primaryHeight: 1440)
    private let builtIn = ScreenGeometry(
        displayID: 2,
        name: "Built-in",
        frame: CGRect(x: -1470, y: 0, width: 1470, height: 956),
        menuBarHeight: 32,
        notch: CGRect(x: -824, y: 924, width: 179, height: 32)
    )
    private let external = ScreenGeometry(
        displayID: 1,
        name: "External",
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        menuBarHeight: 30,
        notch: nil
    )

    private var screens: [ScreenGeometry] { [external, builtIn] }

    func testItemInMenuBarBandIsVisible() {
        let (state, screen) = Classifier.classify(
            frameAX: CGRect(x: 2000, y: 0, width: 30, height: 30),
            screens: screens,
            space: space
        )
        XCTAssertEqual(state, .visible)
        XCTAssertEqual(screen?.name, "External")
    }

    func testItemUnderNotchIsBehindNotch() {
        let (state, screen) = Classifier.classify(
            frameAX: CGRect(x: -800, y: 484, width: 24, height: 24),
            screens: screens,
            space: space
        )
        XCTAssertEqual(state, .behindNotch)
        XCTAssertEqual(screen?.name, "Built-in")
    }

    func testItemHalfUnderTheNotchIsStillVisible() {
        // 右半边露出刘海边缘的项仍然点得到，不能一律算被挡住。
        let (state, _) = Classifier.classify(
            frameAX: CGRect(x: -660, y: 486, width: 40, height: 24),
            screens: screens,
            space: space,
            notchCoverage: 0.5
        )
        XCTAssertEqual(state, .visible)
    }

    func testItemParkedBelowTheBarIsOffBar() {
        // 实测 ToDesk 的 frame 报在屏幕另一头（旧机 (760,607)，本机 (7,831)），离菜单栏很远。
        let (state, screen) = Classifier.classify(
            frameAX: CGRect(x: 760, y: 607, width: 24, height: 24),
            screens: screens,
            space: space
        )
        XCTAssertEqual(state, .offBar)
        XCTAssertEqual(screen?.name, "External")
    }

    func testMissingFrameIsNoFrame() {
        let (state, screen) = Classifier.classify(frameAX: nil, screens: screens, space: space)
        XCTAssertEqual(state, .noFrame)
        XCTAssertNil(screen)
    }

    func testZeroSizedFrameIsNoFrame() {
        let (state, _) = Classifier.classify(
            frameAX: CGRect(x: 10, y: 10, width: 0, height: 0),
            screens: screens,
            space: space
        )
        XCTAssertEqual(state, .noFrame)
    }

    func testFrameOutsideEveryDisplayIsOffBar() {
        let (state, screen) = Classifier.classify(
            frameAX: CGRect(x: 5000, y: 0, width: 20, height: 20),
            screens: screens,
            space: space
        )
        XCTAssertEqual(state, .offBar)
        XCTAssertNil(screen)
    }

    func testClassifyingItemsPreservesOrderAndIdentifiers() {
        let items = [
            RawItem(
                pid: 1,
                appName: "A",
                bundleID: "com.example.a",
                title: "",
                detail: "",
                frameAX: CGRect(x: 2000, y: 0, width: 30, height: 30),
                actions: ["AXPress"],
                order: 0
            ),
            RawItem(
                pid: 2,
                appName: "B",
                bundleID: "com.example.b",
                title: "",
                detail: "",
                frameAX: nil,
                actions: ["AXPress"],
                order: 0
            ),
        ]

        let classified = Classifier.classify(items: items, screens: screens, space: space)
        XCTAssertEqual(classified.map(\.raw.appName), ["A", "B"])
        XCTAssertEqual(classified.map(\.state), [.visible, .noFrame])
        XCTAssertEqual(classified[0].raw.identifier, "com.example.a#1#0")
        XCTAssertEqual(classified[1].raw.identifier, "com.example.b#2#0")
    }

    func testDisplayOrderPutsHiddenItemsFirst() {
        let visible = MenuBarItem(
            raw: RawItem(pid: 1, appName: "Zeta", bundleID: "z", title: "", detail: "",
                         frameAX: CGRect(x: 2000, y: 0, width: 30, height: 30),
                         actions: ["AXPress"], order: 0),
            state: .visible,
            screen: external
        )
        let hidden = MenuBarItem(
            raw: RawItem(pid: 2, appName: "Alpha", bundleID: "a", title: "", detail: "",
                         frameAX: nil, actions: ["AXPress"], order: 0),
            state: .offBar,
            screen: nil
        )
        XCTAssertEqual(Classifier.displayOrder([visible, hidden]).map(\.raw.appName), ["Alpha", "Zeta"])
    }

    func testSystemItemSymbolIsResolvedDuringClassification() {
        let raw = RawItem(
            pid: 400, appName: "Control Center", bundleID: "com.apple.controlcenter",
            title: "", detail: "电池",
            frameAX: CGRect(x: 1400, y: 0, width: 30, height: 24),
            actions: ["AXPress"], order: 1
        )
        let classified = Classifier.classify(items: [raw], screens: screens, space: space)
        XCTAssertEqual(classified[0].symbol, "battery.100")
    }
}