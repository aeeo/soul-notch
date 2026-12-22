import CoreGraphics
import Foundation

/// 报告里的矩形。CoreGraphics 的 `CGRect` 编码在不同平台间不一致，
/// 机读报告统一用这个稳定形状。
public struct RectDTO: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(_ rect: CGRect) {
        self.x = Double(rect.minX)
        self.y = Double(rect.minY)
        self.width = Double(rect.width)
        self.height = Double(rect.height)
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

/// 一个状态项此刻在屏幕上的处境。
///
/// 四态是公开契约的一部分（CLI、MCP、页面都按这些字符串判断），只增不改。
public enum ItemState: String, Codable, Sendable, CaseIterable {
    /// 正常画在菜单栏带里，可以直接点。
    case visible
    /// 画在菜单栏带里，但被刘海盖住。
    case behindNotch
    /// 系统没把它画在菜单栏上（放不下、被收起或停在屏外）。
    case offBar
    /// App 没给出可用坐标（多为空占位项）。
    case noFrame

    /// 用户能不能在菜单栏上直接点到它。被刘海盖住的项虽然「看得见」，
    /// 但点在刘海上，所以不算可点。
    public var isReachable: Bool { self == .visible }

    /// 是否属于「系统没让它可点」的项，抽屉默认排在最前。
    public var isHidden: Bool { !isReachable }

    /// 中文短语，给 CLI 人读输出与界面用。
    public var localizedName: String {
        switch self {
        case .visible: return "可见"
        case .behindNotch: return "被刘海挡住"
        case .offBar: return "不在栏上"
        case .noFrame: return "无坐标"
        }
    }
}

/// 一个状态项在辅助功能树里的原始观感。只装事实，不做判断。
public struct RawItem: Sendable, Equatable {
    public let pid: pid_t
    public let appName: String
    public let bundleID: String?
    public let title: String
    public let detail: String
    public let frameAX: CGRect?
    public let actions: [String]
    /// 该项在它的 App `AXExtrasMenuBar` 里的序号。
    public let order: Int
    public let role: String
    public let subrole: String

    public init(
        pid: pid_t,
        appName: String,
        bundleID: String?,
        title: String,
        detail: String,
        frameAX: CGRect?,
        actions: [String],
        order: Int,
        role: String = "AXMenuBarItem",
        subrole: String = ""
    ) {
        self.pid = pid
        self.appName = appName
        self.bundleID = bundleID
        self.title = title
        self.detail = detail
        self.frameAX = frameAX
        self.actions = actions
        self.order = order
        self.role = role
        self.subrole = subrole
    }

    /// 跨扫描稳定的身份：bundle、pid 加上它在 extras 栏里的位置。
    public var identifier: String {
        "\(bundleID ?? "pid:\(pid)")#\(pid)#\(order)"
    }

    /// 界面上给这一项看的名字。控制中心的项没有 title，名字在 AXDescription 里。
    public var displayName: String {
        let detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !detail.isEmpty { return detail }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        return appName
    }

    /// 是不是控制中心/系统项。它们共用控制中心图标，需要按名字映射符号。
    public var isSystemItem: Bool {
        guard let bundleID else { return false }
        return bundleID == "com.apple.controlcenter"
            || bundleID == "com.apple.systemuiserver"
            || bundleID == "com.apple.TextInputMenuAgent"
            || appName == "控制中心"
            || appName == "Control Center"
    }

    /// 没有任何可读文本的空占位项（控制中心会发布几个）。
    /// 它们可能完全没有 frame，也可能报一个 0×0 的 frame，两种都要算。
    public var isPlaceholder: Bool {
        let hasText = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !hasText else { return false }
        guard let frameAX else { return true }
        return frameAX.width < 1 || frameAX.height < 1
    }

    /// 能否被触发。少数自绘状态项没有 AXPress，只能标成不可直达。
    public var isPressable: Bool { actions.contains("AXPress") }
}

/// 一个状态项加上判定结果与展示线索。
public struct MenuBarItem: Sendable, Equatable, Identifiable {
    public let raw: RawItem
    public let state: ItemState
    public let screen: ScreenGeometry?
    /// 系统项的 SF Symbol 名；第三方项为 nil，界面用 App 图标。
    public let symbol: String?

    public var id: String { raw.identifier }
    public var displayName: String { raw.displayName }
    public var isHidden: Bool { state.isHidden }
    public var isReachable: Bool { state.isReachable }
    public var isPressable: Bool { raw.isPressable }

    public init(raw: RawItem, state: ItemState, screen: ScreenGeometry?, symbol: String? = nil) {
        self.raw = raw
        self.state = state
        self.screen = screen
        self.symbol = symbol
    }
}