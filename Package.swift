// swift-tools-version: 6.0
import PackageDescription

// 灵魂状态栏 / soul-notch
//
// 三个产品：
// - soul-notch：只读 CLI + 单次触发，给脚本与 MCP 用（status / hidden / open）
// - SoulNotch：菜单栏抽屉 App（无状态项、无 Dock 图标）
// - SoulNotchCore：纯逻辑 + 唯一的辅助功能访问点，可单测
//
// 可执行文件名刻意用 SoulNotch 而不是 soul-notch：APFS 大小写不敏感，
// 同名不同大小写的产物会落到同一条路径上（历史上 CLI 因此启动过 GUI）。
let package = Package(
    name: "SoulNotch",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "soul-notch", targets: ["SoulNotchCLI"]),
        .executable(name: "SoulNotch", targets: ["SoulNotchApp"]),
        .library(name: "SoulNotchCore", targets: ["SoulNotchCore"]),
    ],
    targets: [
        .target(
            name: "SoulNotchCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SoulNotchCLI",
            dependencies: ["SoulNotchCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "SoulNotchApp",
            dependencies: ["SoulNotchCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SoulNotchAppTests",
            dependencies: ["SoulNotchApp"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SoulNotchCoreTests",
            dependencies: ["SoulNotchCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)