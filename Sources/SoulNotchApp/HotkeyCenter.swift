import AppKit
import Carbon.HIToolbox

/// 注册结果：成功分「新注册」与「同组合已在注册表里」两种；失败带原因。
enum HotkeyRegistration: Equatable {
    case registered
    case duplicate
    case invalid
    case unavailable(OSStatus)

    var isSuccess: Bool { self == .registered || self == .duplicate }

    /// 给界面与日志共用的一句话说明；`-9868` 是 Carbon 的「组合已被占用」。
    var summary: String {
        switch self {
        case .registered:
            return "已注册"
        case .duplicate:
            return "已注册（同组合）"
        case .invalid:
            return "组合无效：至少要含 ⌃ / ⌥ / ⌘ 之一，且不能是修饰键本身。"
        case .unavailable(let status):
            if status == -9868 {
                // eventHotKeyExistsErr：别的 App（或本 App 旧注册）已占用这个组合。
                return "注册失败（\(status)），可能已被其它 App 占用。"
            }
            return "注册失败（\(status)）。"
        }
    }
}

/// 热键中心的只读面：录制协调器（`HotkeyCoordinator`）与设置页只依赖这个协议，
/// 测试用假实现替换，避免在测试进程里真的 `InstallEventHandler`。
protocol HotkeyRegistering: AnyObject {
    var isRecording: Bool { get }
    var registeredHotkeys: Set<Hotkey> { get }

    func beginRecording()
    func endRecording()
    @discardableResult
    func register(_ hotkey: Hotkey, action: @escaping () -> Void) -> HotkeyRegistration
    func unregisterAll()
    func probe(_ hotkey: Hotkey) -> HotkeyRegistration
}

/// 注册全局快捷键：Carbon 是唯一不需要「输入监控」权限就能拿系统级快捷键的 API。
/// 组合 → id 的注册表放在这里，同一个组合只占一个 Carbon ref、只有一个 action。
final class HotkeyCenter: HotkeyRegistering {
    static let shared = HotkeyCenter()

    /// 事件签名 'SNTC'：与 id 一起标识「我们自己注册的热键」，改了就收不到回调。
    private static let eventSignature = OSType(0x534E5443)

    /// 录制中：所有全局组合都已摘掉，避免按旧组合真的触发抽屉。
    private(set) var isRecording = false

    /// 当前真正生效的组合（按 Carbon 注册成功与否），录制期间为空。
    var registeredHotkeys: Set<Hotkey> { Set(registered.keys) }

    private var refs: [EventHotKeyRef] = []
    private var registered: [Hotkey: UInt32] = [:]
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?
    /// 单调递增，永不复用：Carbon 只把 id 回传给我们，id 复用会让旧动作串到新组合上。
    private var nextID: UInt32 = 1

    private init() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                HotkeyCenter.shared.fire(id: hotKeyID.id)
                return noErr
            },
            1,
            &eventType,
            nil,
            &handler
        )
    }

    /// 注册一枚快捷键。同一个组合重复注册返回 `.duplicate`：不覆盖已有 action、不新增 ref。
    @discardableResult
    func register(_ hotkey: Hotkey, action: @escaping () -> Void) -> HotkeyRegistration {
        if registered[hotkey] != nil { return .duplicate }
        guard hotkey.isUsable else { return .invalid }

        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.eventSignature, id: id)
        let status = RegisterEventHotKey(
            hotkey.keyCode,
            hotkey.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return .unavailable(status) }

        refs.append(ref)
        registered[hotkey] = id
        actions[id] = action
        return .registered
    }

    func unregisterAll() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        registered.removeAll()
        actions.removeAll()
    }

    // MARK: - 录制

    /// 进入录制：先摘掉所有全局组合。已经在录制则直接返回（不重复摘）。
    func beginRecording() {
        guard !isRecording else { return }
        isRecording = true
        unregisterAll()
    }

    /// 退出录制：只改状态，不自动注册；由调用方按当前偏好恢复。
    func endRecording() {
        guard isRecording else { return }
        isRecording = false
    }

    /// 试注册一次再立刻摘掉：只回答「这个组合现在能不能注册」，不留副作用。
    /// 录制中必须可用，否则无法在写偏好前发现冲突。
    func probe(_ hotkey: Hotkey) -> HotkeyRegistration {
        guard hotkey.isUsable else { return .invalid }

        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotkey.keyCode,
            hotkey.carbonModifiers,
            EventHotKeyID(signature: Self.eventSignature, id: id),
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return .unavailable(status) }
        UnregisterEventHotKey(ref)
        return .registered
    }

    fileprivate func fire(id: UInt32) {
        actions[id]?()
    }
}

// MARK: - 录制协调

/// 两枚全局快捷键的角色：标题直接给设置页用。
enum HotkeyRole: Equatable {
    case toggle
    case quit

    var title: String {
        switch self {
        case .toggle: return "开合面板"
        case .quit: return "退出应用"
        }
    }

    var other: HotkeyRole {
        switch self {
        case .toggle: return .quit
        case .quit: return .toggle
        }
    }
}

/// 录制一次提交的结果：协调器负责写偏好与重注册，视图只按结果切换展示。
enum HotkeyCommitResult: Equatable {
    case applied(Hotkey)
    case rejected(String)
    case conflict(String)
}

/// 把「偏好 → 注册」与录制流程收在一处：
/// - `apply()` 是唯一的注册入口，录制中直接跳过（消除偏好通知排队的异步重注册窗口）；
/// - `commit()` 全程同步：写偏好前仍处于录制态，偏好通知只会排队，不会抢先注册新组合。
final class HotkeyCoordinator {
    static let shared = HotkeyCoordinator(center: HotkeyCenter.shared, preferences: .shared)

    var toggleAction: () -> Void = {}
    var quitAction: () -> Void = { NSApp.terminate(nil) }

    private let center: HotkeyRegistering
    private let preferences: Preferences

    init(center: HotkeyRegistering, preferences: Preferences) {
        self.center = center
        self.preferences = preferences
    }

    /// 按当前偏好（重新）注册两枚全局快捷键，返回中文问题清单（不弹窗）。
    /// 录制中直接返回空：此时偏好可能刚被写入、AppDelegate 排队的异步重注册还没执行，
    /// 这里必须让路，否则会提前把新组合注册上、取消掉正在进行的录制。
    @discardableResult
    func apply() -> [String] {
        guard !center.isRecording else { return [] }

        center.unregisterAll()

        let toggle = preferences.toggleHotkey
        let quit = preferences.quitHotkey
        var problems: [String] = []

        let toggleResult = center.register(toggle, action: toggleAction)
        if !toggleResult.isSuccess {
            problems.append("开合 \(toggle.displayString)：\(toggleResult.summary)")
        }

        // 同一个组合只注册开合：否则按一次会同时触发开合与退出，而且 Carbon 对重复组合
        // 直接返回占用错误。这里显式提示，不静默吞掉退出快捷键。
        let quitResult: HotkeyRegistration?
        if toggle == quit {
            quitResult = nil
            problems.append("开合与退出是同一个组合 \(toggle.displayString)，只注册了开合；退出请先换一个组合。")
        } else {
            let result = center.register(quit, action: quitAction)
            quitResult = result
            if !result.isSuccess {
                problems.append("退出 \(quit.displayString)：\(result.summary)")
            }
        }

        DebugLog.write(
            "hotkeys toggle=\(toggle.displayString) result=\(toggleResult.summary) "
                + "quit=\(quit.displayString) result=\(quitResult?.summary ?? "与开合同组合")"
        )
        return problems
    }

    /// 开始录制：先摘掉全局热键，此后按旧组合不会触发抽屉。
    func beginRecording() {
        center.beginRecording()
    }

    /// 取消录制：退出录制态并按当前偏好恢复；返回恢复时的问题。
    func cancelRecording() -> [String] {
        guard center.isRecording else { return [] }
        center.endRecording()
        return apply()
    }

    /// 提交一次录制结果。先试注册，成功才写偏好；写后仍录制的窗口里注册失败则回滚偏好。
    func commit(_ candidate: Hotkey, for role: HotkeyRole) -> HotkeyCommitResult {
        guard center.isRecording else {
            return .rejected("当前不在录制状态，请点一下输入框再按组合键。")
        }
        guard candidate.isUsable else {
            return .rejected("快捷键至少要含 ⌃、⌥ 或 ⌘ 之一。")
        }

        let other = hotkey(for: role.other)
        guard candidate != other else {
            return .rejected("和另一枚快捷键相同（\(candidate.displayString)），请换一个组合。")
        }

        let probe = center.probe(candidate)
        guard probe.isSuccess else {
            center.endRecording()
            var message = conflictMessage(probe)
            let problems = apply()
            if !problems.isEmpty { message += "\n" + problems.joined(separator: "\n") }
            return .conflict(message)
        }

        let old = hotkey(for: role)
        setHotkey(candidate, for: role)
        center.endRecording()
        let problems = apply()

        guard center.registeredHotkeys.contains(candidate) else {
            setHotkey(old, for: role)
            let recovery = apply()
            var message = "注册失败，已保留原快捷键 \(old.displayString)。"
            let all = problems + recovery
            if !all.isEmpty { message += "\n" + all.joined(separator: "\n") }
            return .conflict(message)
        }

        return .applied(candidate)
    }

    // MARK: - 内部

    private func hotkey(for role: HotkeyRole) -> Hotkey {
        switch role {
        case .toggle: return preferences.toggleHotkey
        case .quit: return preferences.quitHotkey
        }
    }

    private func setHotkey(_ hotkey: Hotkey, for role: HotkeyRole) {
        switch role {
        case .toggle: preferences.toggleHotkey = hotkey
        case .quit: preferences.quitHotkey = hotkey
        }
    }

    private func conflictMessage(_ registration: HotkeyRegistration) -> String {
        switch registration {
        case .unavailable, .invalid:
            return "\(registration.summary)已保留原快捷键。"
        case .registered, .duplicate:
            return "注册失败，已保留原快捷键。"
        }
    }
}
