import Foundation
import ServiceManagement

/// 登录项在系统里的真实状态。只有 `.enabled` 算「已开启」，
/// `.requiresApproval` 是「已提交但还等用户在系统设置里允许」。
enum LaunchAtLoginState: Equatable {
    case enabled
    case disabled
    case requiresApproval
    /// 不在 `.app` 里运行（`swift run` / CLI / 测试），SMAppService 没有可注册的主 App。
    case unsupported
}

/// SMAppService 的最小可替换面：真实实现只在 `.app` 里被调用，测试用假实现。
protocol LoginItemService: AnyObject {
    var isBundledApp: Bool { get }
    var systemState: LaunchAtLoginState { get }
    func register() throws
    func unregister() throws
}

/// 真实实现：只碰 `SMAppService.mainApp`，不写任何其它系统设置。
final class SystemLoginItemService: LoginItemService {
    var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var systemState: LaunchAtLoginState {
        guard isBundledApp else { return .unsupported }
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .disabled
        @unknown default:
            return .disabled
        }
    }

    func register() throws {
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

/// 登录自启的唯一入口：开关以系统状态为准。
/// 首次启动在用户从未拨过开关时默认登记一次；之后只由用户拨开关触发，
/// 用户在系统设置里移除后不会自动补回。失败时把开关拨回真实状态并返回可展示的中文原因。
final class LaunchAtLogin {
    static let shared = LaunchAtLogin()

    static let unsupportedMessage = "只有打包成 .app 之后才能设置登录自启。"

    private let service: LoginItemService
    private let preferences: Preferences

    init(service: LoginItemService = SystemLoginItemService(), preferences: Preferences = .shared) {
        self.service = service
        self.preferences = preferences
    }

    /// `.app` 里才允许操作；CLI、`swift run` 与测试进程都是 false。
    var isAvailable: Bool { service.isBundledApp }

    /// 以 SMAppService 为准，不读偏好里的记录。
    var state: LaunchAtLoginState { service.isBundledApp ? service.systemState : .unsupported }

    var isEnabled: Bool { state == .enabled }

    /// 开关下方的说明：不可用、等系统允许、或当前未开启。
    var note: String? {
        switch state {
        case .enabled, .disabled:
            return nil
        case .requiresApproval:
            return "已在系统里登记，还需在 系统设置 › 通用 › 登录项 中允许。"
        case .unsupported:
            return Self.unsupportedMessage
        }
    }

    /// 拨开关：成功返回 nil，失败返回原因；无论成败都把偏好记录同步成系统真实状态。
    /// 拨过之后记下「用户已选择」，首次启动的默认登记不再执行。
    @discardableResult
    func setEnabled(_ enabled: Bool) -> String? {
        preferences.launchAtLoginChosen = true
        guard isAvailable else {
            syncPreference()
            return Self.unsupportedMessage
        }

        // 与真实状态相同就不重复调系统 API（用户可能在开关动画里连点）。
        // `.requiresApproval` 时 isEnabled 为 false，但仍要允许用户取消「已登记待批准」。
        let needsSystemAction = enabled != isEnabled || (!enabled && state == .requiresApproval)
        guard needsSystemAction else {
            syncPreference()
            return note
        }

        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            syncPreference()
            return "设置登录自启失败：\(error.localizedDescription)"
        }

        syncPreference()
        if enabled, state == .requiresApproval {
            return note
        }
        return state == .enabled || !enabled ? nil : note
    }

    /// 首次启动默认开启：只在打包 .app、用户从未拨过开关、且只尝试一次时登记。
    /// 已经登记（enabled / 待批准）只记下「已尝试」，不重复调系统 API。
    @discardableResult
    func enableByDefaultIfNeeded() -> String? {
        guard isAvailable, !preferences.launchAtLoginChosen, !preferences.launchAtLoginDefaulted else {
            return nil
        }
        preferences.launchAtLoginDefaulted = true
        guard state == .disabled else {
            syncPreference()
            return note
        }
        do {
            try service.register()
        } catch {
            syncPreference()
            return "设置登录自启失败：\(error.localizedDescription)"
        }
        syncPreference()
        return state == .requiresApproval ? note : nil
    }

    /// 启动/回到前台时把偏好记录对齐系统真实状态（用户可能在系统设置里改过）。
    /// 只写 UserDefaults，不调注册 API。
    func syncPreference() {
        guard isAvailable else { return }
        preferences.launchAtLogin = (state == .enabled)
    }
}