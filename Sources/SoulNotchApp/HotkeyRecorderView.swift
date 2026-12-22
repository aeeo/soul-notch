import AppKit
import Carbon.HIToolbox
import SwiftUI

/// 录制阶段：纯状态，不碰 Carbon 与窗口，便于单测。
enum HotkeyRecordingPhase: Equatable {
    case idle
    case recording
}

/// 一次按键处理的结果：由视图决定「留下继续录制」还是「结束并提交」。
enum HotkeyRecordingOutcome: Equatable {
    case ignored
    case rejected(String)
    case cancelled
    case recorded(Hotkey)
}

/// 录制状态机：
/// - 空闲时吞不下任何键（返回 `.ignored`，不改变状态）；
/// - Esc 取消并回空闲；
/// - 修饰键本身的键码（54…63，只在 flagsChanged 里出现）忽略；
/// - 组合必须含 ⌃/⌥/⌘ 之一，否则行内提示、但仍留在录制态等下一次按键。
struct HotkeyRecordingSession {
    private(set) var phase: HotkeyRecordingPhase
    private(set) var message: String?

    init() {
        phase = .idle
        message = nil
    }

    mutating func begin() {
        phase = .recording
        message = nil
    }

    mutating func handle(keyCode: UInt16, modifiers: HotkeyModifiers) -> HotkeyRecordingOutcome {
        guard phase == .recording else { return .ignored }

        if keyCode == UInt16(kVK_Escape) {
            phase = .idle
            message = nil
            return .cancelled
        }

        // 54…63 是 ⇧⌃⌥⌘ 等修饰键本身：它们走 flagsChanged，不该被当成一次按键。
        if (54...63).contains(Int(keyCode)) {
            return .ignored
        }

        let hotkey = Hotkey(keyCode: UInt32(keyCode), modifiers: modifiers)
        guard hotkey.isUsable else {
            let text = "快捷键至少要含 ⌃、⌥ 或 ⌘ 之一。"
            message = text
            return .rejected(text)
        }

        // 合法组合只回报结果，是否结束录制由调用方（提交成功/冲突）决定。
        return .recorded(hotkey)
    }

    /// 提交成功或冲突后回空闲并清掉行内提示。
    mutating func finish() {
        phase = .idle
        message = nil
    }

    /// 行内提示错误，但仍留在录制态等用户重按。
    mutating func show(message: String) {
        guard phase == .recording else { return }
        self.message = message
    }
}

extension HotkeyModifiers {
    /// 从 AppKit 事件修饰位（deviceIndependentFlagsMask）映射到 Carbon 修饰位。
    init(eventFlags: NSEvent.ModifierFlags) {
        let flags = eventFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: HotkeyModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        self = modifiers
    }
}

// MARK: - AppKit 控件

/// 录制框：点击成为第一响应者并开始录制；按下组合键交给状态机。
/// 不用 NSEvent 本地监听 / CGEventTap —— 设置窗口本来就能成为 key，控件直接收键盘事件即可。
final class HotkeyRecorderControl: NSView {
    private var session = HotkeyRecordingSession()
    private var currentHotkey: Hotkey = .defaultToggle
    private var otherHotkey: Hotkey = .defaultQuit

    var onBegin: () -> Void = {}
    var onCancel: () -> [String] = { [] }
    var onCommit: (Hotkey) -> HotkeyCommitResult = { _ in .rejected("") }
    var onMessage: (String?) -> Void = { _ in }

    private var observedWindow: NSWindow?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.button)
        setAccessibilityLabel("快捷键录制")
        setAccessibilityHelp("点击开始录制，按下组合键保存，Esc 取消。")
        toolTip = "点击录制，Esc 取消"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var acceptsFirstResponder: Bool { true }

    // MARK: 配置

    func configure(hotkey: Hotkey, otherHotkey: Hotkey) {
        self.otherHotkey = otherHotkey
        // 录制中显示的是「按下组合键…」，结束后由调用方先写 currentHotkey，再被这里覆盖成同一值。
        if session.phase == .idle { currentHotkey = hotkey }
        needsDisplay = true
    }

    /// SwiftUI `dismantleNSView` 调这里：视图被销毁时也要恢复旧组合，别把 isRecording 卡住。
    func cancelIfRecording() {
        cancelRecording()
    }

    // MARK: 事件

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        guard session.phase == .recording else {
            super.keyDown(with: event)
            return
        }
        handle(session.handle(
            keyCode: event.keyCode,
            modifiers: HotkeyModifiers(eventFlags: event.modifierFlags)
        ))
    }

    /// 录制中拦截 ⌘Q / ⌘W / ⌘, 这类主菜单键等价，避免它们在 keyDown 之前被菜单吃掉。
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard session.phase == .recording, event.type == .keyDown else { return false }
        handle(session.handle(
            keyCode: event.keyCode,
            modifiers: HotkeyModifiers(eventFlags: event.modifierFlags)
        ))
        return true
    }

    override func resignFirstResponder() -> Bool {
        // 点击别处 / 窗口失焦：按取消处理，恢复旧组合。
        cancelRecording()
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        if observedWindow !== window {
            if let observedWindow {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSWindow.didResignKeyNotification,
                    object: observedWindow
                )
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSWindow.willCloseNotification,
                    object: observedWindow
                )
            }
            observedWindow = window
            if let window {
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(windowDidResignKey(_:)),
                    name: NSWindow.didResignKeyNotification,
                    object: window
                )
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(windowWillClose(_:)),
                    name: NSWindow.willCloseNotification,
                    object: window
                )
            }
        }

        if window == nil { cancelRecording() }
    }

    @objc private func windowDidResignKey(_ notification: Notification) {
        cancelRecording()
    }

    /// 设置窗口被关闭（不是隐藏）时，控件不一定收到 resignFirstResponder，这里兜底。
    @objc private func windowWillClose(_ notification: Notification) {
        cancelRecording()
    }

    // MARK: 录制流程

    private func beginRecording() {
        guard session.phase == .idle else { return }
        session.begin()
        onMessage(nil)
        onBegin()
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    private func cancelRecording() {
        guard session.phase == .recording else { return }
        session.finish()
        finishCancellation()
    }

    /// 录制态已经结束时也走这里：只负责按当前偏好恢复并回填提示。
    private func finishCancellation() {
        let problems = onCancel()
        onMessage(problems.isEmpty ? nil : problems.joined(separator: "\n"))
        needsDisplay = true
    }

    private func handle(_ outcome: HotkeyRecordingOutcome) {
        switch outcome {
        case .ignored:
            break

        case .rejected(let message):
            onMessage(message)
            needsDisplay = true

        case .cancelled:
            // 状态机已把 phase 置回 idle，这里不能再走带 phase 守卫的 cancelRecording。
            session.finish()
            finishCancellation()

        case .recorded(let candidate):
            if candidate == otherHotkey {
                let message = "和另一枚快捷键相同（\(candidate.displayString)），请换一个组合。"
                session.show(message: message)
                onMessage(message)
                needsDisplay = true
                return
            }

            switch onCommit(candidate) {
            case .applied(let applied):
                session.finish()
                currentHotkey = applied
                onMessage(nil)
            case .rejected(let message):
                session.show(message: message)
                onMessage(message)
            case .conflict(let message):
                session.finish()
                onMessage(message)
            }
            needsDisplay = true
        }
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)

        NSColor.controlBackgroundColor.setFill()
        path.fill()

        let recording = session.phase == .recording
        let borderColor: NSColor = recording ? .controlAccentColor : .separatorColor
        borderColor.setStroke()
        path.lineWidth = recording ? 2 : 1
        path.stroke()

        let text: String
        let fontSize: CGFloat
        if recording {
            text = "按下组合键…（Esc 取消）"
            fontSize = 11
        } else {
            text = currentHotkey.displayString
            fontSize = 12
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: recording ? NSColor.secondaryLabelColor : NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let textRect = NSRect(
            x: rect.minX + 6,
            y: rect.midY - textSize.height / 2,
            width: rect.width - 12,
            height: textSize.height
        )
        (text as NSString).draw(in: textRect, withAttributes: attributes)
    }
}

// MARK: - SwiftUI 包装

/// 设置页「快捷键」两行用的录制控件。回调全部由调用方（`SettingsView`）接到协调器。
struct HotkeyRecorderField: NSViewRepresentable {
    var hotkey: Hotkey
    var otherHotkey: Hotkey
    var onBegin: () -> Void
    var onCancel: () -> [String]
    var onCommit: (Hotkey) -> HotkeyCommitResult
    var onMessage: (String?) -> Void

    func makeNSView(context: Context) -> HotkeyRecorderControl {
        let control = HotkeyRecorderControl()
        apply(to: control)
        return control
    }

    func updateNSView(_ nsView: HotkeyRecorderControl, context: Context) {
        apply(to: nsView)
    }

    static func dismantleNSView(_ nsView: HotkeyRecorderControl, coordinator: ()) {
        nsView.cancelIfRecording()
    }

    private func apply(to control: HotkeyRecorderControl) {
        control.configure(hotkey: hotkey, otherHotkey: otherHotkey)
        control.onBegin = onBegin
        control.onCancel = onCancel
        control.onCommit = onCommit
        control.onMessage = onMessage
    }
}
