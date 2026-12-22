import Foundation

/// 产品身份的唯一定义。版本号只在这里改，Info.plist、CLI、MCP 与报告都从
/// 这里读，避免「App 显示 1.0，报告里还是 0.1」这种漂移。
public enum SoulNotch {
    /// 机器可读的英文名，用于可执行文件、bundle id 与日志。
    public static let identifier = "soul-notch"
    /// 中文名，用于 App 显示名、README 标题与对话。
    public static let displayName = "灵魂状态栏"
    /// 英文显示名，给非中文系统与 Finder 用。
    public static let englishName = "Soul Notch"
    public static let bundleIdentifier = "io.github.aeeo.SoulNotch"
    public static let version = "1.0.0"

    /// 报告结构版本，`version` 字段的值。字段只增不改。
    public static let reportVersion = 1

    public static let repository = "https://github.com/aeeo/soul-notch"
    public static let license = "AGPL-3.0-only"

    /// `CFBundleVersion` 用的纯数字构建号。
    public static var buildNumber: String { "1" }
}