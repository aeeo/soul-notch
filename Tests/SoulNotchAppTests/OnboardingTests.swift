import XCTest

@testable import SoulNotchApp

/// 首启引导状态机：授权读写全部注入，测试不碰 AXIsProcessTrusted / 系统设置。
final class OnboardingTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var preferences: Preferences!
    private var trust: TrustBox!
    private var calls: CallCounter!

    override func setUp() {
        super.setUp()
        suiteName = TemporaryDefaults.onboarding
        defaults = TemporaryDefaults.makeSuite(suiteName)
        preferences = Preferences(defaults: defaults, notificationCenter: NotificationCenter())
        trust = TrustBox()
        calls = CallCounter()
    }

    override func tearDown() {
        preferences = nil
        TemporaryDefaults.cleanUp(defaults, named: suiteName)
        defaults = nil
        trust = nil
        calls = nil
        super.tearDown()
    }

    private func makeModel() -> OnboardingModel {
        OnboardingModel(
            preferences: preferences,
            isTrusted: { [trust] in trust!.trusted },
            requestTrust: { [calls, trust] in
                calls!.requestTrust += 1
                trust!.trusted = true
                return true
            },
            openSystemSettings: { [calls] in calls!.openSettings += 1 }
        )
    }

    func testFirstLaunchStartsAtWelcomeAndNeedsPresentation() {
        trust.trusted = false
        let model = makeModel()

        XCTAssertEqual(model.step, .welcome)
        XCTAssertTrue(model.shouldPresent)
        XCTAssertTrue(model.canAdvance)
    }

    func testWelcomeToPermissionRequiresTrustToAdvance() {
        trust.trusted = false
        let model = makeModel()

        model.advance()
        XCTAssertEqual(model.step, .permission)
        XCTAssertFalse(model.canAdvance)

        // 没授权就再点继续：原地不动，不会偷偷跳过授权页。
        model.advance()
        XCTAssertEqual(model.step, .permission)

        trust.trusted = true
        model.refreshTrust()
        XCTAssertEqual(model.step, .usage)
        XCTAssertTrue(model.canAdvance)
    }

    func testAlreadyOnboardedButUntrustedStartsAtPermission() {
        preferences.hasOnboarded = true
        trust.trusted = false
        let model = makeModel()

        XCTAssertEqual(model.step, .permission)
        XCTAssertTrue(model.shouldPresent)
    }

    func testCompletedAndTrustedNeverPresents() {
        preferences.hasOnboarded = true
        trust.trusted = true
        let model = makeModel()

        XCTAssertFalse(model.shouldPresent)
    }

    func testTrustGainedWhileOnPermissionAutoAdvances() {
        preferences.hasOnboarded = true
        trust.trusted = false
        let model = makeModel()
        XCTAssertEqual(model.step, .permission)

        trust.trusted = true
        model.refreshTrust()
        XCTAssertEqual(model.step, .usage)
        XCTAssertTrue(model.trusted)

        // 已在用法页再轮询：不重复跳，也不回退。
        model.refreshTrust()
        XCTAssertEqual(model.step, .usage)
    }

    func testTrustLostWhileOnUsageFallsBackToPermission() {
        trust.trusted = true
        preferences.hasOnboarded = true
        let model = makeModel()
        model.advance()
        XCTAssertEqual(model.step, .usage)

        trust.trusted = false
        model.refreshTrust()
        XCTAssertEqual(model.step, .permission)
        XCTAssertFalse(model.trusted)
    }

    func testOpenAccessibilitySettingsRequestsTrustThenOpensSettings() {
        trust.trusted = false
        let model = makeModel()
        model.advance()
        XCTAssertEqual(model.step, .permission)

        model.openAccessibilitySettings()

        XCTAssertEqual(calls.requestTrust, 1)
        XCTAssertEqual(calls.openSettings, 1)
        // 假 requestTrust 把状态改成已授权，模型应据此刷新。
        XCTAssertTrue(model.trusted)
        XCTAssertEqual(model.step, .usage)
    }

    func testFinishWritesOnboardedOnly() {
        trust.trusted = true
        let model = makeModel()
        XCTAssertFalse(preferences.hasOnboarded)

        model.finish()

        XCTAssertTrue(preferences.hasOnboarded)
        XCTAssertFalse(preferences.launchAtLogin, "引导不碰登录自启")
        XCTAssertFalse(model.shouldPresent)
    }

    func testFreshModelDoesNotWriteOnboardedOnItsOwn() {
        trust.trusted = false
        let model = makeModel()

        // 「稍后」只关窗，由窗口控制器负责；模型本身不写 hasOnboarded，下次启动仍会出现。
        XCTAssertFalse(preferences.hasOnboarded)
        XCTAssertTrue(model.shouldPresent)
    }

    func testBackNavigation() {
        trust.trusted = true
        let model = makeModel()

        model.back()
        XCTAssertEqual(model.step, .welcome, "欢迎页返回原地")

        model.advance()
        model.advance()
        XCTAssertEqual(model.step, .usage)
        model.back()
        XCTAssertEqual(model.step, .permission)
    }
}

// MARK: - 测试替身

private final class TrustBox {
    var trusted = false
}

private final class CallCounter {
    var requestTrust = 0
    var openSettings = 0
}