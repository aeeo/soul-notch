import CoreGraphics
import XCTest

@testable import SoulNotchCore

final class AXWalkerMatchTests: XCTestCase {
    private func item(
        bundle: String = "com.apple.controlcenter",
        detail: String = "",
        title: String = "",
        order: Int,
        pid: pid_t = 400
    ) -> RawItem {
        RawItem(
            pid: pid,
            appName: "控制中心",
            bundleID: bundle,
            title: title,
            detail: detail,
            frameAX: CGRect(x: 1000, y: 0, width: 24, height: 22),
            actions: ["AXPress"],
            order: order
        )
    }

    func testSameOrderWins() {
        let target = item(detail: "时钟", order: 3)
        let candidate = item(detail: "时钟", order: 3)
        XCTAssertEqual(AXWalker.rank(candidate, against: target), 0)
    }

    func testEmptyTitlesDoNotCollide() {
        // 真实菜单栏项 AXTitle 都是空串；不能因为「空 == 空」就认为同一项。
        let target = item(detail: "时钟", title: "", order: 3)
        let candidate = item(detail: "电池", title: "", order: 1)
        XCTAssertNil(AXWalker.rank(candidate, against: target))
    }

    func testNameMatchWhenOrderDrifts() {
        let target = item(detail: "时钟", order: 3)
        let candidate = item(detail: "时钟", order: 5)
        XCTAssertEqual(AXWalker.rank(candidate, against: target), 1)
    }

    func testOrderFallbackWhenDetailChanges() {
        // 系统项描述会随状态变化（Wi‑Fi，已接入，3格）；这时用 order 兜底。
        let target = item(detail: "Wi‑Fi，已接入，3格", order: 2)
        // App 重启后 pid 变了，identifier 不再相等，此时退回 bundle + order。
        let candidate = item(detail: "Wi‑Fi", order: 2, pid: 500)
        XCTAssertEqual(AXWalker.rank(candidate, against: target), 2)
    }

    func testDifferentBundleNeverMatches() {
        let target = item(detail: "ToDesk", order: 0)
        let candidate = item(bundle: "com.example.other", detail: "ToDesk", order: 0)
        XCTAssertNil(AXWalker.rank(candidate, against: target))
    }

    func testNoMatchWhenBundleSameButNameAndOrderDiffer() {
        let target = item(detail: "时钟", order: 3)
        let candidate = item(detail: "电池", order: 1)
        XCTAssertNil(AXWalker.rank(candidate, against: target))
    }
}
