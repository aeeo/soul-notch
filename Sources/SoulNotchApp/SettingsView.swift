import AppKit
import SoulNotchCore
import SwiftUI

/// 设置窗口根视图：一页滚动到底，不分页签。值一律经 store 的显式 Binding 写回，
/// 不用 @AppStorage（会绕开 Preferences 的钳制，也不发偏好变化通知）。
private let settingLabelWidth: CGFloat = 96

struct SettingsView: View {
    @ObservedObject private var store: SettingsStore
    @State private var copiedDiagnostics = false
    @State private var diagnosticsReset: DispatchWorkItem?

    init(store: SettingsStore) {
        self.store = store
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 24) {
                generalSection
                Divider()
                accessibilitySection
                Divider()
                hotkeySection
                Divider()
                aboutSection
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 560, height: 600)
    }

    // MARK: - 通用

    private var hoverRevealBinding: Binding<Bool> {
        Binding(get: { store.hoverReveal }, set: { store.setHoverReveal($0) })
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(get: { store.launchAtLoginEnabled }, set: { store.setLaunchAtLogin($0) })
    }

    private var generalSection: some View {
        section("通用") {
            settingRow("悬停展开") {
                Toggle("", isOn: hoverRevealBinding)
                    .labelsHidden()
            }

            settingRow("停留时长") {
                NumericSettingField(
                    unit: "秒",
                    digits: 2,
                    range: Preferences.hoverDelayRange,
                    value: store.hoverDelay
                ) { store.setHoverDelay($0) }
            }

            settingRow("移开后收起") {
                NumericSettingField(
                    unit: "秒",
                    digits: 2,
                    range: Preferences.hideDelayRange,
                    value: store.hideDelay
                ) { store.setHideDelay($0) }
            }

            settingRow("最大宽度") {
                NumericSettingField(
                    unit: "%",
                    digits: 0,
                    scale: 0.01,
                    range: Preferences.maxWidthRatioRange,
                    value: store.maxWidthRatio
                ) { store.setMaxWidthRatio($0) }
            }

            Divider()

            settingRow("登录自启") {
                Toggle("", isOn: launchAtLoginBinding)
                    .labelsHidden()
                    .disabled(!store.launchAtLoginAvailable)
            }
            if let note = store.launchAtLoginNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, settingLabelWidth + 12)
            }
        }
    }

    // MARK: - 辅助功能

    private var accessibilitySection: some View {
        section("辅助功能") {
            HStack(spacing: 12) {
                Text("状态")
                    .frame(width: settingLabelWidth, alignment: .leading)
                Text(store.accessibilityTrusted ? "已授权" : "未授权")
                    .foregroundStyle(store.accessibilityTrusted ? Color.gray : Color.orange)
                Spacer(minLength: 8)
                Button("打开系统设置") {
                    AccessibilitySettings.openForTrust()
                }
                Button("重新检查") {
                    store.refreshTrust()
                }
            }
        }
    }

    // MARK: - 快捷键

    private var hotkeySection: some View {
        section("快捷键") {
            HotkeyRecorderRow(role: .toggle, store: store)
            HotkeyRecorderRow(role: .quit, store: store)
            Divider()

            Button("重置为默认") {
                store.resetHotkeysToDefaults()
            }
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        section("关于 \(SoulNotch.displayName)") {
            LabeledContent("版本", value: SoulNotch.version)
            LabeledContent("许可", value: SoulNotch.license)
            if let repository = URL(string: SoulNotch.repository) {
                Link(SoulNotch.repository, destination: repository)
            }

            Divider()

            Text("~/Library/Logs/soul-notch.log")
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)

            HStack(spacing: 10) {
                Button("复制诊断信息") {
                    copyDiagnostics()
                }
                if copiedDiagnostics {
                    Text("已复制")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 支持用的最小事实集：版本、系统、架构、权限、屏幕与日志尾部。
    /// 只读本机状态，不联网。
    private var diagnosticsText: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        // 与 Geometry 的刘海判定同一口径，避免诊断说「有刘海」而岛不展开。
        let notchScreens = ScreenGeometry.current().compactMap(\.notch).count
        var lines = [
            "\(SoulNotch.identifier) \(SoulNotch.version) (build \(build))",
            system,
            "架构 \(Self.architecture)",
            "辅助功能 \(AXWalker.isTrusted() ? "已授权" : "未授权")",
            "屏幕 \(NSScreen.screens.count) 块，其中刘海屏 \(notchScreens) 块",
            "日志 ~/Library/Logs/soul-notch.log（需 SOULNOTCH_DEBUG=1 才有内容）",
            "",
            "--- 日志末尾 ---",
        ]
        lines.append(contentsOf: Self.logTail())
        return lines.joined(separator: "\n")
    }

    private static var architecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// 日志最多取最后 60 行；文件不存在时明确写「无」，免得诊断信息看起来像被截断。
    private static func logTail() -> [String] {
        let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/soul-notch.log")
        guard let content = try? String(contentsOf: url, encoding: .utf8), !content.isEmpty else {
            return ["（无日志）"]
        }
        return content.split(separator: "\n", omittingEmptySubsequences: false).suffix(60).map(String.init)
    }

    private func copyDiagnostics() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(diagnosticsText, forType: .string)
        copiedDiagnostics = true
        // 连点时取消上一个计时，提示时长才对应当前这次点击。
        diagnosticsReset?.cancel()
        let reset = DispatchWorkItem { copiedDiagnostics = false }
        diagnosticsReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }

    // MARK: - 小组件

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 设置行的统一骨架：label 固定宽度，控件从同一条竖线开始，不因文案长短参差。
    private func settingRow<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .frame(width: settingLabelWidth, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }
}

/// 一行录制框：当前组合、另一枚（查重）、行内错误提示都收在这里。
private struct HotkeyRecorderRow: View {
    let role: HotkeyRole
    @ObservedObject var store: SettingsStore
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text(role.title)
                    .frame(width: settingLabelWidth, alignment: .leading)
                HotkeyRecorderField(
                    hotkey: store.hotkey(for: role),
                    otherHotkey: store.otherHotkey(for: role),
                    onBegin: {
                        HotkeyCoordinator.shared.beginRecording()
                    },
                    onCancel: {
                        HotkeyCoordinator.shared.cancelRecording()
                    },
                    onCommit: { candidate in
                        HotkeyCoordinator.shared.commit(candidate, for: role)
                    },
                    onMessage: { newMessage in
                        message = newMessage
                    }
                )
                .frame(width: 170, height: 30)
                Spacer(minLength: 0)
            }
            if let message, !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}