import AppKit
import SwiftUI

/// 设置窗口：普通、可成为 key 的窗口（与常驻的岛面板相反）。单例懒加载，首次 `show()` 才建窗，
/// `--demo` / `--snapshot` 路径不会多开。`show()` 是唯一的打开入口。
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private let store: SettingsStore

    private init(store: SettingsStore = SettingsStore()) {
        self.store = store
        let hosting = NSHostingController(rootView: SettingsView(store: store))
        hosting.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "设置"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: 560, height: 600))
        window.center()
        super.init(window: window)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// 先同步偏好与权限状态，再激活 App，最后把窗口拿到 key 位置。
    func show() {
        store.refresh()
        store.refreshTrust()
        store.refreshLaunchAtLogin()
        NSApp.activate(ignoringOtherApps: true)
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// 从系统设置授权回来时窗口可见就刷新一次状态，不做轮询。
    @objc private func applicationDidBecomeActive() {
        guard window?.isVisible == true else { return }
        store.refresh()
        store.refreshTrust()
        store.refreshLaunchAtLogin()
    }
}