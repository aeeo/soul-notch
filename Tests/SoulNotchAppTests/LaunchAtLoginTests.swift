import XCTest

@testable import SoulNotchApp

/// 登录自启：真实 SMAppService 只在 `.app` 里跑，这里全部用假 service。
final class LaunchAtLoginTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var preferences: Preferences!
    private var service: FakeLoginItemService!
    private var launchAtLogin: LaunchAtLogin!

    override func setUp() {
        super.setUp()
        suiteName = TemporaryDefaults.launchAtLogin
        defaults = TemporaryDefaults.makeSuite(suiteName)
        preferences = Preferences(defaults: defaults, notificationCenter: NotificationCenter())
        service = FakeLoginItemService()
        launchAtLogin = LaunchAtLogin(service: service, preferences: preferences)
    }

    override func tearDown() {
        launchAtLogin = nil
        service = nil
        preferences = nil
        TemporaryDefaults.cleanUp(defaults, named: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testUnsupportedEnvironmentRejectsWithoutTouchingSystem() {
        service.isBundledApp = false

        XCTAssertFalse(launchAtLogin.isAvailable)
        XCTAssertEqual(launchAtLogin.state, .unsupported)
        XCTAssertEqual(launchAtLogin.note, LaunchAtLogin.unsupportedMessage)

        XCTAssertEqual(launchAtLogin.setEnabled(true), LaunchAtLogin.unsupportedMessage)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertFalse(preferences.launchAtLogin)
    }

    func testEnableRegistersOnceAndMirrorsPreference() {
        XCTAssertFalse(launchAtLogin.isEnabled)

        XCTAssertNil(launchAtLogin.setEnabled(true))
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertEqual(service.unregisterCalls, 0)
        XCTAssertTrue(launchAtLogin.isEnabled)
        XCTAssertTrue(preferences.launchAtLogin)
        XCTAssertNil(launchAtLogin.note)
    }

    func testDisableUnregistersAndMirrorsPreference() {
        service.systemState = .enabled
        preferences.launchAtLogin = true

        XCTAssertNil(launchAtLogin.setEnabled(false))
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertFalse(launchAtLogin.isEnabled)
        XCTAssertFalse(preferences.launchAtLogin)
    }

    func testFailureRevertsSwitchToRealStateAndReportsReason() {
        service.registerError = TestError("登录项被系统拒绝")

        let message = launchAtLogin.setEnabled(true)
        XCTAssertNotNil(message)
        XCTAssertTrue(message?.contains("设置登录自启失败") == true, message ?? "nil")
        XCTAssertTrue(message?.contains("登录项被系统拒绝") == true, message ?? "nil")
        XCTAssertFalse(launchAtLogin.isEnabled, "失败后开关必须回到真实状态")
        XCTAssertFalse(preferences.launchAtLogin)
        XCTAssertEqual(service.registerCalls, 1)
    }

    func testRequiresApprovalKeepsSwitchOffAndExplains() {
        service.stateAfterRegister = .requiresApproval

        let message = launchAtLogin.setEnabled(true)
        XCTAssertEqual(launchAtLogin.state, .requiresApproval)
        XCTAssertFalse(launchAtLogin.isEnabled, "只有 .enabled 才算开")
        XCTAssertFalse(preferences.launchAtLogin)
        XCTAssertTrue(message?.contains("登录项") == true, message ?? "nil")
    }

    func testSameStateDoesNotCallSystemAgain() {
        XCTAssertNil(launchAtLogin.setEnabled(false))
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertEqual(service.unregisterCalls, 0)

        service.systemState = .enabled
        XCTAssertNil(launchAtLogin.setEnabled(true))
        XCTAssertEqual(service.registerCalls, 0)
    }

    func testDisablingRequiresApprovalStillUnregisters() {
        service.stateAfterRegister = .requiresApproval
        launchAtLogin.setEnabled(true)
        XCTAssertEqual(launchAtLogin.state, .requiresApproval)
        XCTAssertFalse(launchAtLogin.isEnabled)
        XCTAssertEqual(service.unregisterCalls, 0)

        // 已登记待批准时 isEnabled 为 false，但用户仍要能取消登记。
        XCTAssertNil(launchAtLogin.setEnabled(false))
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertEqual(launchAtLogin.state, .disabled)
    }

    func testSyncPreferenceFollowsSystemStateWithoutRegistering() {
        service.systemState = .enabled
        launchAtLogin.syncPreference()
        XCTAssertTrue(preferences.launchAtLogin)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertEqual(service.unregisterCalls, 0)

        service.systemState = .disabled
        launchAtLogin.syncPreference()
        XCTAssertFalse(preferences.launchAtLogin)
    }

    func testSyncPreferenceIsNoOpOutsideApp() {
        service.isBundledApp = false
        launchAtLogin.syncPreference()
        XCTAssertNil(defaults.object(forKey: Preferences.Key.launchAtLogin))
    }

    func testDefaultEnableRegistersOnlyOnce() {
        XCTAssertNil(launchAtLogin.enableByDefaultIfNeeded())
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertTrue(launchAtLogin.isEnabled)
        XCTAssertTrue(preferences.launchAtLoginDefaulted)
        XCTAssertFalse(preferences.launchAtLoginChosen, "默认登记不算用户选择")

        XCTAssertNil(launchAtLogin.enableByDefaultIfNeeded())
        XCTAssertEqual(service.registerCalls, 1, "只尝试一次，不重复登记")
    }

    func testDefaultEnableDoesNotOverrideExistingSystemState() {
        service.systemState = .enabled
        XCTAssertNil(launchAtLogin.enableByDefaultIfNeeded())
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertTrue(preferences.launchAtLoginDefaulted)
    }

    func testDefaultEnableSkippedAfterUserToggledOff() {
        XCTAssertNil(launchAtLogin.setEnabled(false))
        XCTAssertTrue(preferences.launchAtLoginChosen)

        XCTAssertNil(launchAtLogin.enableByDefaultIfNeeded())
        XCTAssertEqual(service.registerCalls, 0, "用户拨过开关后不再默认开启")
    }

    func testDefaultEnableSkippedOutsideApp() {
        service.isBundledApp = false
        XCTAssertNil(launchAtLogin.enableByDefaultIfNeeded())
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertFalse(preferences.launchAtLoginDefaulted)
    }

    // MARK: - 卸载清理（--uninstall-login-item）

    private func runUninstall() -> (code: Int32, out: [String], err: [String]) {
        var out: [String] = []
        var err: [String] = []
        let code = runUninstallLoginItem(
            service: service,
            out: { out.append($0) },
            err: { err.append($0) }
        )
        return (code, out, err)
    }

    func testUninstallLoginItemUnregistersOnceWhenEnabled() {
        service.systemState = .enabled

        let result = runUninstall()

        XCTAssertEqual(result.code, 0)
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertTrue(result.out.contains { $0.contains("注销前 status=enabled") }, result.out.joined())
        XCTAssertTrue(result.out.contains { $0.contains("注销后 status=disabled") }, result.out.joined())
        XCTAssertTrue(result.out.contains { $0.contains("登录项已注销") }, result.out.joined())
        XCTAssertTrue(result.err.isEmpty, result.err.joined())
    }

    func testUninstallLoginItemUnregistersApprovalPendingItem() {
        service.systemState = .requiresApproval

        let result = runUninstall()

        XCTAssertEqual(result.code, 0)
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertTrue(result.out.contains { $0.contains("注销前 status=requiresApproval") }, result.out.joined())
    }

    func testUninstallLoginItemSkipsSystemCallWhenAlreadyDisabled() {
        service.systemState = .disabled

        let result = runUninstall()

        XCTAssertEqual(result.code, 0)
        XCTAssertEqual(service.unregisterCalls, 0)
        XCTAssertTrue(result.out.contains { $0.contains("注销前 status=disabled") }, result.out.joined())
        XCTAssertTrue(result.out.contains { $0.contains("注销后 status=disabled") }, result.out.joined())
        XCTAssertFalse(result.out.contains { $0.contains("登录项已注销") }, "没登记就不该声称注销过")
    }

    func testUninstallLoginItemOutsideAppExitsTwoWithoutTouchingSystem() {
        service.isBundledApp = false

        let result = runUninstall()

        XCTAssertEqual(result.code, 2)
        XCTAssertEqual(service.registerCalls, 0)
        XCTAssertEqual(service.unregisterCalls, 0)
        XCTAssertTrue(result.err.contains { $0.contains(".app") }, result.err.joined())
        XCTAssertFalse((result.out + result.err).contains { $0.contains("已清理") }, "失败不能打印已清理")
        XCTAssertTrue(result.out.isEmpty, "不在 .app 里不打印任何注销状态")
    }

    func testUninstallLoginItemFailureExitsTwoAndNeverClaimsCleaned() {
        service.systemState = .enabled
        service.unregisterError = TestError("操作被系统拒绝")

        let result = runUninstall()

        XCTAssertEqual(result.code, 2)
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertTrue(result.err.contains { $0.contains("操作被系统拒绝") }, result.err.joined())
        XCTAssertTrue(result.err.contains { $0.contains("登录项未清理") }, result.err.joined())
        XCTAssertFalse((result.out + result.err).contains { $0.contains("已清理") }, "失败不能打印已清理")
    }

    func testUninstallLoginItemReportsResidualStateAsFailure() {
        service.systemState = .enabled
        service.unregisterLeavesEnabled = true

        let result = runUninstall()

        XCTAssertEqual(result.code, 2)
        XCTAssertEqual(service.unregisterCalls, 1)
        XCTAssertTrue(result.err.contains { $0.contains("登录项未清理") }, result.err.joined())
        XCTAssertFalse((result.out + result.err).contains { $0.contains("登录项已注销") }, "状态没清掉就不能说已注销")
    }
}

// MARK: - 假实现

private struct TestError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

private final class FakeLoginItemService: LoginItemService {
    var isBundledApp = true
    var systemState: LaunchAtLoginState = .disabled
    var stateAfterRegister: LaunchAtLoginState?
    var registerError: Error?
    var unregisterError: Error?
    /// 模拟系统注销后状态没有真正清掉的情况。
    var unregisterLeavesEnabled = false
    private(set) var registerCalls = 0
    private(set) var unregisterCalls = 0

    func register() throws {
        registerCalls += 1
        if let registerError { throw registerError }
        systemState = stateAfterRegister ?? .enabled
    }

    func unregister() throws {
        unregisterCalls += 1
        if let unregisterError { throw unregisterError }
        if !unregisterLeavesEnabled {
            systemState = .disabled
        }
    }
}