import CoreGraphics
import XCTest

@testable import SoulNotchCore

final class GeometryTests: XCTestCase {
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

    func testNotchConvertsToAccessibilitySpace() {
        let notch = space.notchAX(for: builtIn)
        XCTAssertEqual(notch, CGRect(x: -824, y: 484, width: 179, height: 32))
    }

    func testMenuBarBandConvertsToAccessibilitySpace() {
        let band = space.menuBarBandAX(for: external)
        XCTAssertEqual(band, CGRect(x: 0, y: 0, width: 2560, height: 30))
    }

    func testRoundTripKeepsRectangle() {
        let rect = CGRect(x: 120, y: 200, width: 30, height: 24)
        XCTAssertEqual(space.nsRect(fromAX: space.axRect(fromNS: rect)), rect)
    }

    func testScreenWithoutNotchReportsNone() {
        XCTAssertNil(external.notch)
        XCTAssertFalse(external.hasNotch)
    }

    func testNotchRectFromAuxiliaryAreas() {
        // 本机实测：内建屏 1470 宽、刘海 179 宽、两侧辅助区 646/645。
        let notch = ScreenGeometry.notchRect(
            frame: CGRect(x: -1470, y: 0, width: 1470, height: 956),
            auxiliaryTopLeftWidth: 646,
            auxiliaryTopRightWidth: 645,
            safeAreaTop: 32
        )
        XCTAssertEqual(notch, CGRect(x: -824, y: 924, width: 179, height: 32))
    }

    func testNotchRectNeedsSafeAreaAndBothAuxiliaryAreas() {
        let frame = CGRect(x: 0, y: 0, width: 1470, height: 956)
        XCTAssertNil(ScreenGeometry.notchRect(
            frame: frame,
            auxiliaryTopLeftWidth: 646,
            auxiliaryTopRightWidth: 645,
            safeAreaTop: 0
        ))
        XCTAssertNil(ScreenGeometry.notchRect(
            frame: frame,
            auxiliaryTopLeftWidth: nil,
            auxiliaryTopRightWidth: 645,
            safeAreaTop: 32
        ))
        XCTAssertNil(ScreenGeometry.notchRect(
            frame: frame,
            auxiliaryTopLeftWidth: 1470,
            auxiliaryTopRightWidth: 0,
            safeAreaTop: 32
        ))
    }

    func testRectDTOEncodesStableShape() throws {
        let data = try JSONEncoder().encode(RectDTO(CGRect(x: 1, y: 2, width: 3, height: 4)))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Double])
        XCTAssertEqual(object, ["x": 1, "y": 2, "width": 3, "height": 4])
    }
}