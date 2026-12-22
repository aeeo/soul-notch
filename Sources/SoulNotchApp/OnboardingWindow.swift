import AppKit
import SoulNotchCore
import SwiftUI

/// 首启引导的三步。顺序即页签顺序，`rawValue` 也用来显示「1/3」。
enum OnboardingStep: Int, CaseIterable, Equatable {
    case welcome
    case permission
    case usage

    var index: Int { rawValue + 1 }
}

/// 引导的状态机：只持有步骤与授权状态，窗口与轮询由 `OnboardingWindowController` 负责。
/// 起始页：没走完引导从「欢迎」开始；走完但权限掉了直接从「授权」开始，不重复欢迎。
final class OnboardingModel: ObservableObject {
    @Published private(set) var step: OnboardingStep
    @Published private(set) var trusted: Bool

    private let preferences: Preferences
    private let isTrusted: () -> Bool
    private let requestTrust: () -> Bool
    private let openSystemSettings: () -> Void

    init(
        preferences: Preferences = .shared,
        isTrusted: @escaping () -> Bool = { AXWalker.isTrusted() },
        requestTrust: @escaping () -> Bool = { AXWalker.requestTrust() },
        openSystemSettings: @escaping () -> Void = { AccessibilitySettings.open() }
    ) {
        self.preferences = preferences
        self.isTrusted = isTrusted
        self.requestTrust = requestTrust
        self.openSystemSettings = openSystemSettings

        let now = isTrusted()
        self.trusted = now
        self.step = preferences.hasOnboarded ? .permission : .welcome
    }

    /// 首启（没走完）或辅助功能没授权都要出现。
    var shouldPresent: Bool { !preferences.hasOnboarded || !trusted }

    /// 欢迎页总能继续；授权页必须真的授权后才能进用法页（授权后由 1s 轮询自动推进）。
    var canAdvance: Bool {
        switch step {
        case .welcome: return true
        case .permission: return trusted
        case .usage: return true
        }
    }

    func advance() {
        guard canAdvance else { return }
        switch step {
        case .welcome: step = .permission
        case .permission: step = .usage
        case .usage: break
        }
    }

    func back() {
        switch step {
        case .welcome: break
        case .permission: step = .welcome
        case .usage: step = .permission
        }
    }

    /// 每 1s 调一次：无弹窗，只读授权状态。授权后停在授权页就自动进用法页；
    /// 用法页发现权限掉了退回授权页，避免「开始使用」时权限已经失效。
    func refreshTrust() {
        let now = isTrusted()
        if now != trusted { trusted = now }
        if trusted, step == .permission {
            step = .usage
        } else if !trusted, step == .usage {
            step = .permission
        }
    }

    /// 打开系统设置前先主动请求一次：否则新 App 可能还没出现在辅助功能列表里。
    func openAccessibilitySettings() {
        _ = requestTrust()
        refreshTrust()
        openSystemSettings()
    }

    /// 「开始使用」：写 hasOnboarded，下次启动不再出现（权限掉了仍会出现在授权页）。
    func finish() {
        preferences.hasOnboarded = true
    }
}

// MARK: - 窗口

/// 引导窗口：普通、可成为 key 的窗口（岛面板仍不允许成为 key）。
/// 单例懒加载；`presentIfNeeded()` 是唯一入口，`--demo` / `--snapshot` 不会走到这里。
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    static let shared = OnboardingWindowController()

    private let model: OnboardingModel
    private var pollTimer: Timer?

    private init() {
        let model = OnboardingModel()
        self.model = model

        let hosting = NSHostingController(
            rootView: OnboardingView(
                model: model,
                onClose: { OnboardingWindowController.shared.dismiss() },
                onFinish: { OnboardingWindowController.shared.finish() }
            )
        )
        hosting.sizingOptions = []

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "欢迎使用\(SoulNotch.displayName)"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: 560, height: 420))
        window.center()

        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        stopPolling()
    }

    /// 只在不满足「已走完引导且已授权」时出现；不阻塞岛与全局快捷键。
    func presentIfNeeded() {
        // 先读一次真实授权：从启动到 0.4s 后真正展示之间，用户可能已经在系统设置里授权。
        model.refreshTrust()
        guard model.shouldPresent else { return }
        present()
    }

    func present() {
        model.refreshTrust()
        DebugLog.write("onboarding present step=\(model.step) trusted=\(model.trusted)")
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        startPolling()
    }

    /// 「稍后」与红叉：不写 hasOnboarded，下次启动继续出现。
    func dismiss() {
        window?.close()
    }

    /// 「开始使用」：写 hasOnboarded 后关窗。
    func finish() {
        model.finish()
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        stopPolling()
    }

    // MARK: 轮询

    private func startPolling() {
        stopPolling()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.model.refreshTrust()
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}

// MARK: - 视图

/// 引导根视图：三步共用一个窗框，底部按钮随步骤变化。
struct OnboardingView: View {
    @ObservedObject var model: OnboardingModel
    var onClose: () -> Void
    var onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Text("\(model.step.index)/\(OnboardingStep.allCases.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 8)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()
                .padding(.vertical, 14)

            footer
        }
        .padding(28)
        .frame(width: 560, height: 420)
    }

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .welcome:
            welcome
        case .permission:
            permission
        case .usage:
            usage
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "menubar.rectangle")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(.tint)
            Text("欢迎使用\(SoulNotch.displayName)")
                .font(.title2.weight(.semibold))
            Text("带刘海的 MacBook 上，菜单栏放不下的图标会被系统直接藏起来。\n灵魂状态栏把它们摊开在刘海下的一行岛里，点一下就能打开它自己的菜单。")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("它不隐藏、不搬动、不改菜单栏设置。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "lock.shield")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(.orange)
            Text("需要辅助功能权限")
                .font(.title2.weight(.semibold))
            Text("读取「哪些图标被藏起来了」并向图标发一次点击，都要走 macOS 的辅助功能接口。灵魂状态栏只读枚举、一次只点一项，不改系统设置。")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Circle()
                    .fill(model.trusted ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(model.trusted ? "已授权" : "未授权")
                    .font(.callout.weight(.medium))
                if !model.trusted {
                    Text("授权后会自动进入下一步，不用重启。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)

            Text("在 系统设置 › 隐私与安全性 › 辅助功能 里勾选「\(SoulNotch.displayName)」。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var usage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "hand.point.up.left")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(.tint)
            Text("怎么用")
                .font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 10) {
                usageRow("menubar.arrow.down.rectangle", "鼠标停在刘海上，稍等片刻展开成一行图标")
                usageRow("cursorarrow.click", "点其中一项：岛收起，并打开它自己的菜单")
                usageRow("escape", "Esc、点岛外或鼠标离开，岛自动收起")
                usageRow("keyboard", "⌃⌥N 开合、⌃⌥Q 退出；可在设置里改")
            }
            Text("所有偏好都在岛的最后一格「设置」里，改动立即生效。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func usageRow(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 18)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var footer: some View {
        HStack(spacing: 10) {
            if model.step == .usage {
                Button("返回") { model.back() }
            }
            Spacer()
            if model.step != .usage {
                Button("稍后") { onClose() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            switch model.step {
            case .welcome:
                Button("继续") { model.advance() }
                    .keyboardShortcut(.defaultAction)
            case .permission:
                Button("重新检查") { model.refreshTrust() }
                if model.trusted {
                    Button("继续") { model.advance() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("打开系统设置") { model.openAccessibilitySettings() }
                        .keyboardShortcut(.defaultAction)
                }
            case .usage:
                Button("开始使用") { onFinish() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}