import XCTest

@testable import SoulNotchApp

/// genie 切片几何：纯函数，验证展开/收起两个端点与中段漏斗。
final class GenieGeometryTests: XCTestCase {
    private let size = CGSize(width: 425, height: 76)
    private let rows = GenieGeometry.rows

    private func frame(_ row: Int, _ progress: Double) -> CGRect {
        GenieGeometry.sliceFrame(row: row, progress: progress, size: size)
    }

    func testFullyExpandedReassemblesOriginalFrame() {
        let sliceHeight = size.height / CGFloat(rows)
        for row in 0..<rows {
            let slice = frame(row, 1)
            XCTAssertEqual(slice.minX, 0, accuracy: 0.001)
            XCTAssertEqual(slice.width, size.width, accuracy: 0.001)
            XCTAssertEqual(slice.height, sliceHeight, accuracy: 0.001)
            // 行 0 在最上面。
            XCTAssertEqual(slice.minY, size.height - CGFloat(row + 1) * sliceHeight, accuracy: 0.001)
        }
    }

    func testCollapsedSlidesIntoNarrowSlotAtAnchor() {
        // 播放器会钳到 2% 高度，所以宽度略大于纯 slot；仍然应该是窄缝。
        let slotWidth = size.width * CGFloat(GenieGeometry.slotScale)
        for row in 0..<rows {
            let slice = frame(row, 0)
            XCTAssertGreaterThanOrEqual(slice.width, slotWidth - 0.5)
            XCTAssertLessThan(slice.width, slotWidth * 1.2)
            XCTAssertEqual(slice.midX, size.width / 2, accuracy: 0.001)
            XCTAssertGreaterThan(slice.minY, size.height - 4, "收起时贴在顶边")
        }
    }

    func testMidProgressFunnelIsWiderAtBottom() {
        let top = frame(0, 0.5)
        let bottom = frame(rows - 1, 0.5)
        XCTAssertGreaterThan(bottom.width, top.width, "底边先展开，顶边滞后")
        XCTAssertGreaterThan(top.minY, bottom.minY, "顶边钉在锚点，底边向下长")
        XCTAssertLessThanOrEqual(top.maxY, size.height + 0.001)
    }

    func testFramesStayInsideView() {
        for progress in stride(from: 0.0, through: 1.0, by: 0.05) {
            for row in 0..<rows {
                let slice = frame(row, progress)
                XCTAssertGreaterThanOrEqual(slice.minX, -0.001)
                XCTAssertLessThanOrEqual(slice.maxX, size.width + 0.001)
                XCTAssertGreaterThanOrEqual(slice.minY, -0.001)
                XCTAssertLessThanOrEqual(slice.maxY, size.height + 0.001)
            }
        }
    }

    func testEasingEndpoints() {
        XCTAssertEqual(GenieGeometry.easeOutCubic(0), 0, accuracy: 0.0001)
        XCTAssertEqual(GenieGeometry.easeOutCubic(1), 1, accuracy: 0.0001)
        XCTAssertEqual(GenieGeometry.easeInCubic(0), 0, accuracy: 0.0001)
        XCTAssertEqual(GenieGeometry.easeInCubic(1), 1, accuracy: 0.0001)
    }
}