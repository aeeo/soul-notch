import CoreGraphics
import XCTest

@testable import SoulNotchCore

final class ReportTests: XCTestCase {
    private let space = AXSpace(primaryHeight: 1440)

    func testScreenRectanglesAreReportedInAccessibilitySpace() {
        let builtIn = ScreenGeometry(
            displayID: 2,
            name: "Built-in",
            frame: CGRect(x: -1470, y: 0, width: 1470, height: 956),
            menuBarHeight: 32,
            notch: CGRect(x: -824, y: 924, width: 179, height: 32)
        )

        let report = StatusReport(
            items: [],
            screens: [builtIn],
            space: space,
            accessibilityTrusted: true,
            capturedAt: Date(timeIntervalSince1970: 0)
        )

        // AppKit y=0 是屏幕底边；主显示器高 1440，所以内建屏的顶边落在 ax y=484。
        XCTAssertEqual(report.screens[0].frame.y, 484)
        XCTAssertEqual(report.screens[0].frame.x, -1470)
        XCTAssertEqual(report.screens[0].notch?.y, 484)
        XCTAssertEqual(report.screens[0].notch?.x, -824)
        XCTAssertEqual(report.screens[0].notch?.width, 179)
        XCTAssertEqual(report.coordinateSpace, "ax-global")
    }

    func testItemFrameIsNotConvertedTwice() {
        let raw = RawItem(
            pid: 1,
            appName: "Demo",
            bundleID: "com.example.demo",
            title: "",
            detail: "",
            frameAX: CGRect(x: 2000, y: 0, width: 30, height: 30),
            actions: ["AXPress"],
            order: 0
        )
        let item = MenuBarItem(raw: raw, state: .visible, screen: nil)

        let report = StatusReport(
            items: [item],
            screens: [],
            space: space,
            accessibilityTrusted: true,
            capturedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(report.items[0].frame?.x, 2000)
        XCTAssertEqual(report.items[0].frame?.y, 0)
    }

    func testJSONCarriesVersionAndCoordinateSpace() throws {
        let report = StatusReport(
            items: [],
            screens: [],
            space: space,
            accessibilityTrusted: true,
            capturedAt: Date(timeIntervalSince1970: 0)
        )
        let data = try report.jsonData()
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 1)
        XCTAssertEqual(object["coordinateSpace"] as? String, "ax-global")
        XCTAssertEqual(object["capturedAt"] as? String, "1970-01-01T00:00:00Z")
        XCTAssertEqual((object["app"] as? [String: Any])?["version"] as? String, SoulNotch.version)
    }

    func testSummaryCountsHiddenAndReachable() throws {
        let visible = MenuBarItem(
            raw: RawItem(pid: 1, appName: "A", bundleID: "a", title: "", detail: "",
                         frameAX: CGRect(x: 2000, y: 0, width: 30, height: 30),
                         actions: ["AXPress"], order: 0),
            state: .visible, screen: nil
        )
        let behind = MenuBarItem(
            raw: RawItem(pid: 2, appName: "B", bundleID: "b", title: "", detail: "时钟",
                         frameAX: CGRect(x: 600, y: 0, width: 40, height: 24),
                         actions: ["AXPress"], order: 0),
            state: .behindNotch, screen: nil
        )
        let placeholder = MenuBarItem(
            raw: RawItem(pid: 3, appName: "Control Center", bundleID: "com.apple.controlcenter",
                         title: "", detail: "",
                         frameAX: CGRect(x: 0, y: 832, width: 0, height: 0),
                         actions: [], order: 0),
            state: .noFrame, screen: nil
        )
        let report = StatusReport(
            items: [visible, behind, placeholder],
            screens: [], space: space, accessibilityTrusted: true,
            capturedAt: Date(timeIntervalSince1970: 0)
        )
        XCTAssertEqual(report.summary.total, 3)
        XCTAssertEqual(report.summary.hidden, 2)
        XCTAssertEqual(report.summary.reachable, 1)
        XCTAssertEqual(report.summary.pressable, 2)
        XCTAssertEqual(report.summary.placeholder, 1)
        XCTAssertEqual(report.summary.effectiveTotal, 2)
        XCTAssertEqual(report.summary.effectiveHidden, 1)
        XCTAssertEqual(report.items[2].pressable, false)
    }
}
