import Foundation

/// 测试共享的临时偏好域。
///
/// 固定 suite 名（不再每个用例一个 UUID）：一个测试类最多对应一个域，
/// 但值只留在进程内，不落 `~/Library/Preferences`。
///
/// 原因：偏好目录里的 plist 由 cfprefsd 代写，测试进程（含夜间沙箱）删不掉，
/// 只靠 `removePersistentDomain` 会留下空 plist。这里直接换成进程内实现，
/// 从源头不产生文件；`tearDown` 仍先 `removePersistentDomain`、再尝试删同名
/// plist（删除失败只打日志，不让测试假红）。
enum TemporaryDefaults {
    /// PreferencesTests
    static let preferences = "io.github.aeeo.SoulNotch.tests.Preferences"
    /// SettingsModelTests
    static let settingsModel = "io.github.aeeo.SoulNotch.settings.tests.SettingsModel"
    /// HotkeyCoordinatorTests
    static let hotkeyCoordinator = "io.github.aeeo.SoulNotch.coordinator.tests.HotkeyCoordinator"
    /// OnboardingTests
    static let onboarding = "io.github.aeeo.SoulNotch.onboarding.tests.Onboarding"
    /// LaunchAtLoginTests
    static let launchAtLogin = "io.github.aeeo.SoulNotch.launchAtLogin.tests.LaunchAtLogin"
    /// HotkeyRecorderTests
    static let hotkeyRecorder = "io.github.aeeo.SoulNotch.recorder.tests.HotkeyRecorder"

    /// 建一个干净的固定域：进程内存储，先清域，再顺手删上次可能留下的 plist。
    static func makeSuite(_ suiteName: String) -> UserDefaults {
        let defaults = InMemoryDefaults(fixedSuiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        removePlist(named: suiteName)
        return defaults
    }

    /// 先 `removePersistentDomain`，再显式删 `~/Library/Preferences/<suite>.plist`。
    static func cleanUp(_ defaults: UserDefaults?, named suiteName: String) {
        defaults?.removePersistentDomain(forName: suiteName)
        defaults?.synchronize()
        removePlist(named: suiteName)
    }

    /// 显式删文件；失败只打日志。
    static func removePlist(named suiteName: String) {
        let file = preferencesDirectory.appendingPathComponent("\(suiteName).plist")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            try FileManager.default.removeItem(at: file)
        } catch {
            print("TemporaryDefaults: 删除 \(file.path) 失败：\(error)")
        }
    }

    /// 与 `scripts/clean-test-prefs.sh` 看同一个目录：都取 `$HOME/Library/Preferences`。
    private static var preferencesDirectory: URL {
        let home = ProcessInfo.processInfo.environment["HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Preferences", isDirectory: true)
    }
}

/// 测试专用：只存在内存里的 `UserDefaults`，不向磁盘写任何偏好。
private final class InMemoryDefaults: UserDefaults {
    private var storage: [String: Any] = [:]

    init(fixedSuiteName: String) {
        super.init(suiteName: fixedSuiteName)!
    }

    override func object(forKey defaultName: String) -> Any? {
        storage[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        if let value {
            storage[defaultName] = value
        } else {
            storage.removeValue(forKey: defaultName)
        }
    }

    override func removeObject(forKey defaultName: String) {
        storage.removeValue(forKey: defaultName)
    }

    override func removePersistentDomain(forName domainName: String) {
        storage.removeAll()
    }

    override func bool(forKey defaultName: String) -> Bool {
        storage[defaultName] as? Bool ?? false
    }

    override func double(forKey defaultName: String) -> Double {
        (storage[defaultName] as? NSNumber)?.doubleValue ?? 0
    }

    override func data(forKey defaultName: String) -> Data? {
        storage[defaultName] as? Data
    }

    override func synchronize() -> Bool {
        true
    }
}