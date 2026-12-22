import Foundation
import SoulNotchCore

// MARK: - 参数

let arguments = Array(CommandLine.arguments.dropFirst())
let flags = Set(arguments.filter { $0.hasPrefix("-") })
let positional = arguments.filter { !$0.hasPrefix("-") }
let command = positional.first ?? "status"
let rest = Array(positional.dropFirst())

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func requireAccessibility() {
    guard AXWalker.isTrusted() else {
        fail(
            """
            soul-notch 需要辅助功能权限才能读取和触发状态项。

            打开 系统设置 › 隐私与安全性 › 辅助功能，勾选运行 soul-notch 的 App
            （Terminal / iTerm，或 灵魂状态栏 本体），然后重试。
            退出码 2 表示没权限，不是「没有状态项」。
            """,
            code: 2
        )
    }
}

func value(for flag: String) -> String? {
    guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else {
        return nil
    }
    return arguments[index + 1]
}

switch command {
case "status":
    requireAccessibility()
    runStatus(json: flags.contains("--json"), verbose: flags.contains("--verbose") || flags.contains("-v"))
case "hidden":
    requireAccessibility()
    runHidden(json: flags.contains("--json"))
case "open":
    requireAccessibility()
    runOpen(query: rest.joined(separator: " "), identifier: value(for: "--id"), json: flags.contains("--json"))
case "help", "--help", "-h":
    print(usageText())
case "version", "--version":
    print("\(SoulNotch.identifier) \(SoulNotch.version) (\(SoulNotch.displayName))")
default:
    fail("unknown command: \(command)\n\n\(usageText())", code: 64)
}

// MARK: - status

func runStatus(json: Bool, verbose: Bool) {
    let report = StatusReport(scan: Scanner.scan())
    if json {
        writeJSON(report)
        return
    }
    printHuman(report: report, verbose: verbose)
}

func printHuman(report: StatusReport, verbose: Bool) {
    print("\(SoulNotch.displayName) \(report.app.version)")
    for screen in report.screens {
        let notch = screen.notch.map { String(format: "刘海 %.0fx%.0f", $0.width, $0.height) } ?? "无刘海"
        print("  \(screen.name)  \(notch)  菜单栏 \(Int(screen.menuBarHeight)) pt")
    }

    let items = report.items.filter { !$0.placeholder }
    let visible = items.filter { $0.state == .visible }.count
    let behind = items.filter { $0.state == .behindNotch }.count
    let offBar = items.filter { $0.state == .offBar }.count
    let noFrame = items.filter { $0.state == .noFrame }.count

    print("")
    print("状态项 \(items.count)：可见 \(visible) / 被刘海挡住 \(behind) / 不在栏上 \(offBar) / 无坐标 \(noFrame)")
    if report.summary.placeholder > 0 {
        print("（另有 \(report.summary.placeholder) 个空占位项未计入）")
    }

    let hidden = report.items.filter { !$0.reachable && !$0.placeholder }
    guard !hidden.isEmpty else {
        print("没有藏起来的图标")
        return
    }
    print("")
    for item in hidden {
        var line = "  \(item.displayName)  —  \(item.app)  [\(item.state.localizedName)]"
        if !item.pressable { line += " 不可直接触发" }
        if verbose { line += "  id=\(item.id) frame=\(item.frame.map { "(\(Int($0.x)),\(Int($0.y)))" } ?? "-")" }
        print(line)
    }
}

// MARK: - hidden

func runHidden(json: Bool) {
    let scan = Scanner.scan()
    let filtered = Classifier.displayOrder(
        scan.items.filter { !$0.isReachable && !$0.raw.isPlaceholder }
    )
    let report = StatusReport(
        items: filtered,
        screens: scan.screens,
        space: scan.space,
        accessibilityTrusted: scan.accessibilityTrusted,
        capturedAt: scan.capturedAt
    )
    if json {
        writeJSON(report)
        return
    }
    guard !filtered.isEmpty else {
        print("没有藏起来的图标")
        return
    }
    for item in filtered {
        print("\(item.displayName)\t\(item.raw.appName)\t\(item.state.rawValue)")
    }
}

// MARK: - open

struct PressReport: Encodable {
    struct Item: Encodable {
        let id: String
        let app: String
        let displayName: String
        let bundleID: String?
    }

    let version = SoulNotch.reportVersion
    let item: Item
    let errorCode: Int
    let verified: Bool
    let sent: Bool

    init(outcome: PressOutcome) {
        self.item = Item(
            id: outcome.item.identifier,
            app: outcome.item.appName,
            displayName: outcome.item.displayName,
            bundleID: outcome.item.bundleID
        )
        self.errorCode = outcome.errorCode
        self.verified = outcome.verified
        self.sent = outcome.sent
    }
}

func runOpen(query: String, identifier: String?, json: Bool) {
    let outcome: PressOutcome?
    if let identifier, !identifier.isEmpty {
        outcome = AXWalker.press(identifier: identifier)
    } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        outcome = AXWalker.press(query: query)
    } else {
        fail("usage: soul-notch open <app 名或项名> | soul-notch open --id <identifier>", code: 64)
    }

    guard let outcome else { fail("没有匹配的状态项", code: 1) }

    let report = PressReport(outcome: outcome)
    if json {
        writeJSON(report)
    } else if report.errorCode == -1 {
        print("未发送：\(report.item.displayName) 不支持 AXPress，只能在它自己的 App 里操作")
    } else if report.sent {
        print("已发送 AXPress：\(report.item.displayName)（\(report.item.app)） verified=\(report.verified)")
    } else {
        print("已发送 AXPress 但没验证到目标面板：\(report.item.displayName) error=\(report.errorCode)")
    }
    exit(report.sent ? 0 : 3)
}

// MARK: - 输出

func writeJSON<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(value) else { fail("JSON 编码失败") }
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
}

func usageText() -> String {
    """
    soul-notch — 灵魂状态栏：看清并够到刘海藏起来的图标

    用法
      soul-notch status [--json] [-v]        列出所有状态项与判定
      soul-notch hidden [--json]            只列被藏起来的图标与名称
      soul-notch open <app 或项名> [--json]  按下匹配到的一项（AXPress）
      soul-notch open --id <identifier>     按 id 精确按下
      soul-notch version

    选项
      --json          机读输出（字段只增不改，version 恒为 1）
      -v, --verbose   列出 id 与 frame

    退出码
      0 成功   1 没匹配   2 辅助功能未授权   3 已按下但没验证到
      64 用法错误

    权限
      读取与触发状态项需要辅助功能：系统设置 › 隐私与安全性 › 辅助功能
    """
}
