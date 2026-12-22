import AppKit

@MainActor
final class MotionPolicy {
    static let system = MotionPolicy()

    private(set) var reduceMotion: Bool
    var expansionDuration: TimeInterval { reduceMotion ? 0 : 0.42 }
    var collapseDuration: TimeInterval { reduceMotion ? 0 : 0.34 }
    var relayoutDuration: TimeInterval { reduceMotion ? 0 : 0.18 }

    private var displayOptionsObserver: NSObjectProtocol?
    private var terminationObserver: NSObjectProtocol?

    init(reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
    }

    private init() {
        let workspace = NSWorkspace.shared
        reduceMotion = workspace.accessibilityDisplayShouldReduceMotion
        displayOptionsObserver = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshSystemPreference()
            }
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.removeObservers()
            }
        }
        // 补读首次读取与注册之间可能发生的设置变更。
        refreshSystemPreference()
    }

    private func refreshSystemPreference() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func removeObservers() {
        if let displayOptionsObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(displayOptionsObserver)
            self.displayOptionsObserver = nil
        }
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
    }
}
