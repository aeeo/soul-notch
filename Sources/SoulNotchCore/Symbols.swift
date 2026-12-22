import Foundation

/// 系统状态项的符号映射。
///
/// 控制中心的项共用同一个 App 图标；按 `AXDescription` 的名字映射到 SF Symbol
/// 才认得出哪个是 Wi‑Fi、哪个是电池。纯字符串匹配，不碰辅助功能，可单测。
public enum ItemSymbol {
    /// 顺序即优先级：越靠前越具体。命中多个时取最长的关键词。
    private static let table: [(symbol: String, keywords: [String])] = [
        ("wifi", ["wi-fi", "wifi", "无线局域网", "airport", "wi\u{2011}fi"]),
        ("battery.100", ["电池", "battery", "电量"]),
        ("battery.25", ["低电量模式", "low power mode", "energy saver"]),
        ("bluetooth", ["蓝牙", "bluetooth"]),
        ("speaker.wave.2.fill", ["声音", "音量", "sound", "volume"]),
        ("clock", ["时钟", "日期与时间", "clock", "时间"]),
        ("moon.fill", ["专注", "勿扰", "focus", "do not disturb"]),
        ("rectangle.on.rectangle", ["屏幕镜像", "screen mirroring", "镜像"]),
        ("display", ["显示器", "display"]),
        ("keyboard", ["键盘亮度", "keyboard brightness"]),
        ("textformat", ["输入法", "input menu", "拼音", "双拼", "五笔"]),
        ("music.note", ["音乐", "music", "正在播放", "now playing"]),
        ("record.circle", ["屏幕录制", "录屏", "screen recording"]),
        ("lock.shield", ["vpn", "虚拟专用网络"]),
        ("mic.fill", ["麦克风", "microphone", "mic"]),
        ("airdrop", ["隔空投送", "airdrop"]),
        ("rectangle.split.3x1.rectangle", ["台前调度", "stage manager"]),
        ("circle.lefthalf.filled", ["浅色", "深色", "外观", "appearance"]),
        ("hourglass", ["屏幕使用时间", "screen time"]),
        ("captions.bubble", ["实时字幕", "live captions"]),
        ("clock.arrow.circlepath", ["时间机器", "time machine"]),
        ("accessibility", ["辅助功能快捷键", "accessibility shortcuts"]),
        ("keyboard.badge.ellipsis", ["表情与符号", "emoji", "表情符号"]),
        ("switch.2", ["控制中心", "control center", "bento"]),
        ("person.crop.circle", ["快速用户切换", "fast user switching"]),
        ("bell.badge", ["通知", "notifications"]),
        ("apple.logo", ["apple"]),
    ]

    /// 给系统项挑符号；第三方 App 返回 nil，交给 App 图标。
    ///
    /// 先看项自己的名字（AXDescription / AXTitle），再看 App 名：
    /// 所有系统项的 App 名都是「控制中心」，一起参与匹配会把每一项都压成同一个图标。
    public static func symbol(for item: RawItem) -> String? {
        guard item.isSystemItem else { return nil }
        let ownName = [item.detail, item.title]
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if let symbol = lookup(ownName) { return symbol }
        return lookup(item.appName.lowercased())
    }

    /// 文本 → 符号。暴露出来方便单测，也允许将来给用户自定义映射。
    public static func lookup(_ text: String) -> String? {
        let haystack = text.lowercased()
        guard !haystack.isEmpty else { return nil }

        var best: (symbol: String, length: Int)?
        for entry in table {
            for keyword in entry.keywords where haystack.contains(keyword) {
                if keyword.count > (best?.length ?? 0) {
                    best = (entry.symbol, keyword.count)
                }
            }
        }
        return best?.symbol
    }

    /// 界面上某类项的兜底符号。
    public static func fallbackSymbol(state: ItemState) -> String {
        switch state {
        case .visible: return "menubar.rectangle"
        case .behindNotch: return "menubar.rectangle"
        case .offBar: return "arrow.up.forward.app"
        case .noFrame: return "questionmark.square.dashed"
        }
    }
}