import XCTest

@testable import SoulNotchApp
import SoulNotchCore

/// 岛的新几何：挂在刘海下缘的浮动小窗。固定屏幕数据，不读 NSScreen。
final class IslandLayoutTests: XCTestCase {
    /// 本机内建屏：1470×956，菜单栏 33，刘海 179×32，刘海下缘 y=924。
    private let notched = ScreenGeometry(
        displayID: 1,
        name: "内建",
        frame: CGRect(x: 0, y: 0, width: 1470, height: 956),
        menuBarHeight: 33,
        notch: CGRect(x: 645.5, y: 924, width: 179, height: 32)
    )

    /// 外接屏：1920×1080，菜单栏 24，没有刘海。
    private let plain = ScreenGeometry(
        displayID: 2,
        name: "外接",
        frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        menuBarHeight: 24,
        notch: nil
    )

    func testExpandedFrameHangsBelowNotchWithGap() {
        let frame = IslandLayout.expandedFrame(
            on: notched,
            contentWidth: 380,
            maxWidthRatio: 0.86
        )

        XCTAssertEqual(frame.maxY, 924 - IslandLayout.tailGap, accuracy: 0.001)
        XCTAssertLessThan(frame.maxY, 924, "窗口顶边必须在刘海下缘之下，不覆盖刘海")
        XCTAssertEqual(frame.width, 380 + 28, accuracy: 0.001)
        XCTAssertEqual(frame.height, 8 + 8 + 52 + 8, accuracy: 0.001)
        XCTAssertEqual(frame.midX, 735, accuracy: 0.001, "横向对准刘海中心")
    }

    func testExpandedFrameUsesMenuBarWhenNoNotch() {
        let frame = IslandLayout.expandedFrame(
            on: plain,
            contentWidth: 300,
            maxWidthRatio: 0.86
        )

        let bandBottom = plain.menuBarBand.minY
        XCTAssertEqual(frame.maxY, bandBottom - IslandLayout.tailGap, accuracy: 0.001)
        XCTAssertEqual(frame.width, 328, accuracy: 0.001)
        XCTAssertEqual(frame.midX, 960, accuracy: 0.001)
    }

    func testExpandedFrameCapsWidthByPreference() {
        let frame = IslandLayout.expandedFrame(
            on: notched,
            contentWidth: 2000,
            maxWidthRatio: 0.86
        )
        XCTAssertEqual(frame.width, 1470 * 0.86, accuracy: 0.001)
        XCTAssertEqual(frame.midX, 735, accuracy: 0.001)

        let narrow = IslandLayout.expandedFrame(
            on: notched,
            contentWidth: 2000,
            maxWidthRatio: 0.5
        )
        XCTAssertEqual(narrow.width, 735, accuracy: 0.001)
    }

    func testZeroPercentStillKeepsMinimumUsableWidth() {
        let frame = IslandLayout.expandedFrame(
            on: notched,
            contentWidth: 2000,
            maxWidthRatio: 0
        )
        XCTAssertEqual(frame.width, IslandLayout.minWidth, accuracy: 0.001)
        XCTAssertLessThanOrEqual(frame.maxX, notched.frame.maxX - IslandLayout.screenMargin + 0.001)
    }

    func testExpandedFrameKeepsMinimumWidthForFewItems() {
        let frame = IslandLayout.expandedFrame(
            on: notched,
            contentWidth: 10,
            maxWidthRatio: 0.86
        )
        XCTAssertEqual(frame.width, IslandLayout.minWidth, accuracy: 0.001)
    }

    func testExpandedFrameClampsToScreenEdge() {
        let leftNotch = ScreenGeometry(
            displayID: 3,
            name: "偏左",
            frame: CGRect(x: 0, y: 0, width: 1470, height: 956),
            menuBarHeight: 33,
            notch: CGRect(x: 10, y: 924, width: 180, height: 32)
        )
        let frame = IslandLayout.expandedFrame(
            on: leftNotch,
            contentWidth: 380,
            maxWidthRatio: 0.86
        )
        XCTAssertEqual(frame.minX, IslandLayout.screenMargin, accuracy: 0.001)
        XCTAssertEqual(frame.width, 408, accuracy: 0.001)
    }

    func testContentTopClearsTail() {
        XCTAssertEqual(
            IslandLayout.contentTop,
            IslandLayout.tailHeight + IslandLayout.contentGap,
            accuracy: 0.001
        )
    }
}