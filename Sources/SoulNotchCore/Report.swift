import AppKit
import Foundation

/// 一次完整扫描的结果。CLI 与 App 共用，避免两边各写一套枚举 + 判定。
public struct ScanResult: Sendable {
    public let items: [MenuBarItem]
    public let screens: [ScreenGeometry]
    public let space: AXSpace
    public let capturedAt: Date
    public let accessibilityTrusted: Bool

    public init(
        items: [MenuBarItem],
        screens: [ScreenGeometry],
        space: AXSpace,
        capturedAt: Date = Date(),
        accessibilityTrusted: Bool
    ) {
        self.items = items
        self.screens = screens
        self.space = space
        self.capturedAt = capturedAt
        self.accessibilityTrusted = accessibilityTrusted
    }

}

/// `soul-notch status --json` 输出的文档。
///
/// 所有矩形都是**辅助功能全局坐标**（左上原点，锚定主显示器左上角），
/// 与 `AXPosition`/`AXSize` 一致。字段只增不改，`version` 恒为 1。
public struct StatusReport: Codable, Sendable {
    public struct AppInfo: Codable, Sendable {
        public let name: String
        public let displayName: String
        public let version: String

        public init() {
            self.name = SoulNotch.identifier
            self.displayName = SoulNotch.displayName
            self.version = SoulNotch.version
        }
    }

    public struct ScreenSummary: Codable, Sendable {
        public let name: String
        public let displayID: UInt32
        public let frame: RectDTO
        public let menuBarHeight: Double
        public let hasNotch: Bool
        public let notch: RectDTO?

        public init(screen: ScreenGeometry, space: AXSpace) {
            self.name = screen.name
            self.displayID = screen.displayID
            self.frame = RectDTO(space.axRect(fromNS: screen.frame))
            self.menuBarHeight = Double(screen.menuBarHeight)
            self.hasNotch = screen.hasNotch
            self.notch = screen.notch.map { RectDTO(space.axRect(fromNS: $0)) }
        }
    }

    public struct ItemReport: Codable, Sendable {
        public let id: String
        public let app: String
        public let bundleID: String?
        public let pid: Int32
        public let title: String
        public let detail: String
        public let displayName: String
        public let symbol: String?
        public let system: Bool
        public let pressable: Bool
        public let placeholder: Bool
        public let state: ItemState
        public let reachable: Bool
        public let frame: RectDTO?
        public let screen: String?
        public let actions: [String]
        public let role: String

        public init(item: MenuBarItem) {
            let raw = item.raw
            self.id = raw.identifier
            self.app = raw.appName
            self.bundleID = raw.bundleID
            self.pid = raw.pid
            self.title = raw.title
            self.detail = raw.detail
            self.displayName = raw.displayName
            self.symbol = item.symbol
            self.system = raw.isSystemItem
            self.pressable = raw.isPressable
            self.placeholder = raw.isPlaceholder
            self.state = item.state
            self.reachable = item.state.isReachable
            self.frame = raw.frameAX.map(RectDTO.init)
            self.screen = item.screen?.name
            self.actions = raw.actions
            self.role = raw.role
        }
    }

    public struct Summary: Codable, Sendable {
        public let total: Int
        public let visible: Int
        public let behindNotch: Int
        public let offBar: Int
        public let noFrame: Int
        public let hidden: Int
        public let reachable: Int
        public let pressable: Int
        /// 没有文字、frame 为 nil 或 0×0 的空占位项（控制中心会发布几个）。
        public let placeholder: Int
        /// 去掉空占位项之后的项数，与界面列表的口径一致。
        public let effectiveTotal: Int
        /// 去掉空占位项之后仍然不够得着的项数，与界面分组、footer 的口径一致。
        public let effectiveHidden: Int

        public init(items: [MenuBarItem]) {
            let placeholders = items.filter(\.raw.isPlaceholder).count
            self.total = items.count
            self.visible = items.filter { $0.state == .visible }.count
            self.behindNotch = items.filter { $0.state == .behindNotch }.count
            self.offBar = items.filter { $0.state == .offBar }.count
            self.noFrame = items.filter { $0.state == .noFrame }.count
            self.hidden = items.filter(\.isHidden).count
            self.reachable = items.filter(\.isReachable).count
            self.pressable = items.filter(\.isPressable).count
            self.placeholder = placeholders
            self.effectiveTotal = items.count - placeholders
            self.effectiveHidden = self.effectiveTotal - self.visible
        }
    }

    public let version: Int
    public let app: AppInfo
    public let capturedAt: String
    public let coordinateSpace: String
    public let accessibilityTrusted: Bool
    public let screens: [ScreenSummary]
    public let items: [ItemReport]
    public let summary: Summary

    public init(
        items: [MenuBarItem],
        screens: [ScreenGeometry],
        space: AXSpace,
        accessibilityTrusted: Bool,
        capturedAt: Date = Date()
    ) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        self.version = SoulNotch.reportVersion
        self.app = AppInfo()
        self.capturedAt = formatter.string(from: capturedAt)
        self.coordinateSpace = "ax-global"
        self.accessibilityTrusted = accessibilityTrusted
        self.screens = screens.map { ScreenSummary(screen: $0, space: space) }
        self.items = items.map(ItemReport.init)
        self.summary = Summary(items: items)
    }

    public init(scan: ScanResult) {
        self.init(
            items: scan.items,
            screens: scan.screens,
            space: scan.space,
            accessibilityTrusted: scan.accessibilityTrusted,
            capturedAt: scan.capturedAt
        )
    }

    /// 稳定、可 diff 的 JSON。
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
