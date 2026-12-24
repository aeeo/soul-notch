本文档由 UI/UX 整改评审产生，是只读代码分析后的书面建议，未在本机验证编译效果，实施前需要在 macOS 环境里构建确认。

## soul-notch

目标不是把设置页做成通用设置面板，而是让设置和引导看起来像从刘海抽屉延伸出来的同一产品。

### 1. 建立共享材质 token

新建 `Sources/SoulNotchApp/NotchTheme.swift`：

```swift
enum NotchTheme {
    static let background = Color(red: 0.075, green: 0.075, blue: 0.075)
    static let card = Color.white.opacity(0.06)
    static let cardStrong = Color.white.opacity(0.09)
    static let border = Color.white.opacity(0.08)
    static let text = Color.white.opacity(0.92)
    static let secondary = Color.white.opacity(0.58)
    static let accent = Color(red: 0.56, green: 0.64, blue: 1.0) // #8FA3FF

    static let panelRadius: CGFloat = 16
    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 8
}
```

同时让 `IslandPanel.swift:45-65` 的 `IslandBackground` 复用 `NotchTheme.background` 和 `NotchTheme.border`，避免岛屿和设置页各写一套黑色。

### 2. 给设置和引导窗口统一深色玻璃背景

建议在 `NotchTheme.swift` 增加一个 AppKit 背景视图：

```swift
struct NotchBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
```

在 `SettingsView` 和 `OnboardingView` 的根 `ZStack` 中：

```swift
ZStack {
    NotchBackdrop()
    Color.black.opacity(0.58)
    // 现有 ScrollView / VStack
}
```

并统一：

- 圆角：`16`
- 细边框：`Color.white.opacity(0.08)`
- 根视图：`.preferredColorScheme(.dark)`
- 强调色：`.tint(NotchTheme.accent)`

### 3. 调整窗口壳

`soul-notch/Sources/SoulNotchApp/SettingsWindow.swift` 的 `SettingsWindowController.init`：

```swift
window.appearance = NSAppearance(named: .darkAqua)
window.titlebarAppearsTransparent = true
window.titleVisibility = .hidden
window.styleMask.insert(.fullSizeContentView)
window.isOpaque = false
window.backgroundColor = .clear
```

`OnboardingWindow.swift` 的窗口初始化做同样设置，让标题栏和内容区不再出现“系统白壳 + 深色内容”的断层。

### 4. 把 `section` 改成深色卡片

`SettingsView.swift:213-223` 当前只是：

```swift
VStack(alignment: .leading, spacing: 10) {
    Text(title).font(.headline)
    content()
}
```

改为：

```swift
VStack(alignment: .leading, spacing: 10) {
    Text(title)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(NotchTheme.secondary)
    content()
}
.padding(12)
.background(
    NotchTheme.card,
    in: RoundedRectangle(cornerRadius: NotchTheme.cardRadius, style: .continuous)
)
.overlay(
    RoundedRectangle(cornerRadius: NotchTheme.cardRadius, style: .continuous)
        .stroke(NotchTheme.border, lineWidth: 1)
)
```

同时把 `SettingsView.body` 中 L22、L24、L26 的三个 `Divider()` 去掉，区块之间依靠卡片间距 `16` 区分。

### 5. 统一文字、控件和间距

- `settingRow` 的标签显式改成 `.foregroundStyle(NotchTheme.text)`，不要依赖默认 `.primary`。
- `SettingsView` 根 `VStack` 的区块间距由 24 降到 16，配合卡片留白，避免“卡片内紧、卡片间散”。
- `HotkeyRecorderView.swift:286-310` 中的：
  - `NSColor.controlBackgroundColor` 改为 `NSColor(calibratedWhite: 0.12, alpha: 1)`
  - 文字改为 `NSColor.white.withAlphaComponent(0.90)` / `0.55`
  - 录制态边框使用 `NotchTheme.accent`
- 原生 `Toggle`、`Picker`、`TextField` 保留系统控件，但依赖窗口 `.darkAqua` 外观和 `.tint(NotchTheme.accent)`，不需要逐个自绘。

### 6. 引导页做同样处理

`OnboardingWindow.swift:196-221` 的 `OnboardingView`：

- 使用同一个 `NotchBackdrop` + 深色遮罩
- 删除内容区 `Divider()`
- 页面内容放进一个 `cardRadius: 12` 的深色卡片
- 主/次按钮统一 tint `NotchTheme.accent`
- 保留 560×420 尺寸和 28pt 外边距即可。
