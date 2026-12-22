import XCTest

@testable import SoulNotchApp
@testable import SoulNotchCore

/// 点击失败的岛内提示：nil / 未送达要有提示并可重试，已送达必须保持原行为（直接收起、无提示）。
final class IslandFailureNoticeTests: XCTestCase {
    private var defaults: UserDefaults?
    private let suite = "io.github.aeeo.SoulNotch.island.failure.tests"

    override func setUp() {
        super.setUp()
        defaults = TemporaryDefaults.makeSuite(suite)
    }

    override func tearDown() {
        TemporaryDefaults.cleanUp(defaults, named: suite)
        defaults = nil
        super.tearDown()
    }

    private func makeController(
        demo: Bool = false,
        press: @escaping (RawItem) -> PressOutcome?
    ) -> IslandController {
        IslandController(
            demoMode: demo,
            preferences: Preferences(defaults: defaults ?? .standard),
            press: press,
            pressQueue: nil,
            startBackground: false
        )
    }

    private func item(_ name: String) -> MenuBarItem {
        let raw = RawItem(
            pid: 4242,
            appName: "DemoApp",
            bundleID: "space.soul.demo",
            title: name,
            detail: name,
            frameAX: nil,
            actions: ["AXPress"],
            order: 1
        )
        return MenuBarItem(raw: raw, state: .offBar, screen: nil)
    }

    private func outcome(_ item: MenuBarItem, errorCode: Int, verified: Bool) -> PressOutcome {
        PressOutcome(item: item.raw, errorCode: errorCode, verified: verified)
    }

    func testNilOutcomeShowsNoticeAndRetryPressesExactlyOnceMore() {
        let target = item("ToDesk")
        var presses = 0
        let controller = makeController { _ in
            presses += 1
            return nil
        }

        controller.beginPress(target)
        XCTAssertTrue(controller.failureButton.isHidden == false, "nil 结果应显示提示")
        XCTAssertEqual(controller.failureButton.title, "「ToDesk」没有响应 · 点此重试")
        XCTAssertEqual(presses, 1)

        controller.failureButton.performClick(nil)
        XCTAssertEqual(presses, 2, "点提示应再发一次 AXPress")
        XCTAssertEqual(controller.failureButton.title, "这个图标可能已经不在菜单栏了")
        XCTAssertFalse(controller.failureButton.isEnabled, "第二次失败后不再允许继续点")

        controller.failureButton.performClick(nil)
        XCTAssertEqual(presses, 2, "重试只允许一次，不重复发 AXPress")
    }

    func testUnverifiedErrorMinusOneAlsoShowsNoticeAndRetries() {
        let target = item("Bartender 图标")
        var presses = 0
        let controller = makeController { item in
            presses += 1
            let result = PressOutcome(item: item, errorCode: -1, verified: false)
            return result
        }

        controller.beginPress(target)
        XCTAssertFalse(controller.failureButton.isHidden)
        XCTAssertEqual(controller.failureButton.title, "「Bartender 图标」没有响应 · 点此重试")
        XCTAssertEqual(presses, 1)

        controller.failureButton.performClick(nil)
        XCTAssertEqual(presses, 2)
        XCTAssertEqual(controller.failureButton.title, "这个图标可能已经不在菜单栏了")
    }

    func testSentOutcomeShowsNoNotice() {
        let target = item("ToDesk")
        var presses = 0
        let controller = makeController { item in
            presses += 1
            return PressOutcome(item: item, errorCode: 0, verified: false)
        }

        controller.beginPress(target)
        XCTAssertEqual(presses, 1)
        XCTAssertTrue(controller.failureButton.isHidden, "sent=true 不显示提示")
        XCTAssertEqual(controller.failureButton.title, "")
    }

    func testDemoFailurePanelRendersToPNG() throws {
        let controller = makeController(demo: true) { _ in nil }
        controller.beginPress(item("ToDesk"))
        let path = NSTemporaryDirectory() + "soul-notch-demo-failure.png"
        try? FileManager.default.removeItem(atPath: path)
        controller.snapshot(to: path)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        XCTAssertGreaterThan(data.count, 1000, "失败提示应能在面板里离屏渲染")
    }

    func testDemoModeReproducesNoticeWithoutTouchingAX() {
        var presses = 0
        let controller = makeController(demo: true) { _ in
            presses += 1
            return nil
        }

        controller.beginPress(item("ToDesk"))
        XCTAssertEqual(presses, 0, "--demo 不应调用真实 AXPress")
        XCTAssertFalse(controller.failureButton.isHidden)
        XCTAssertEqual(controller.failureButton.title, "「ToDesk」没有响应 · 点此重试")

        controller.failureButton.performClick(nil)
        XCTAssertEqual(controller.failureButton.title, "这个图标可能已经不在菜单栏了")
        XCTAssertEqual(presses, 0)
    }
}
