# SoulNotch · 灵魂状态栏

刘海挡住了菜单栏图标？把鼠标停在刘海上，展开抽屉，点一下就能打开原来的菜单。

**macOS 14+** · [AGPL-3.0-only](LICENSE) · [灵魂软件工厂](https://soul.wamodel.com/)

[下载预览版](https://github.com/aeeo/soul-notch/releases/latest) · [在线体验](https://soul.wamodel.com/notch/) · [从源码构建](#从源码构建) · [提交需求](mailto:hearhear@foxmail.com)

[![SoulNotch 网页交互演示（示例数据）](docs/demo.gif)](https://soul.wamodel.com/notch/)

*网页交互演示，使用示例数据。点击图片可以亲自试用。*

## 能做什么

- **找回被刘海挡住的图标**：抽屉里列出被系统藏起来的菜单栏项目，每个图标下显示应用名；点一下打开应用自己的菜单。
- **不重新排列菜单栏**：不隐藏、不搬动图标，也不额外占用一个菜单栏位置。
- **悬停或快捷键**：鼠标移到刘海展开；默认 `⌃⌥N` 开合，`Esc` 收起。悬停延迟、收起延迟、最大宽度、登录自启和快捷键都可以在设置里调整。
- **只在本机工作**：用辅助功能读取状态项并触发原来的菜单，不联网。

## 安装

到 [Releases](https://github.com/aeeo/soul-notch/releases/latest) 下载 `SoulNotch-<版本>.zip` 或 `.dmg`（arm64 + x86_64），解压或打开后把应用拖进「应用程序」。要求 macOS 14 或更高版本。

预览包是 ad-hoc 签名、未公证的：首次打开会被 Gatekeeper 拦下，需要到「系统设置 → 隐私与安全性」点「仍要打开」，或在 Finder 里右键 App →「打开」→「仍要打开」。升级后可能需要重新授权。

发布页同时提供 `SHA256SUMS`；下载后可在文件所在目录运行 `shasum -a 256 -c SHA256SUMS --ignore-missing` 校验。

## 第一次使用

1. 启动后，按引导在「系统设置 → 隐私与安全性 → 辅助功能」授权。SoulNotch 用这个权限读取状态项，点击时触发它自己的菜单。
2. 将鼠标移到刘海处，或按 `⌃⌥N` 展开抽屉。每个图标下方都显示应用名称。
3. 移开鼠标或按 `Esc` 收起。最后一格是设置，可以更改快捷键、悬停延迟与收起延迟；默认 `⌃⌥Q` 退出。

想先看效果，可以用模拟数据启动，无需授权：

```bash
build/SoulNotch.app/Contents/MacOS/SoulNotch --demo
```

## 权限与隐私

- **辅助功能**：读取被挡住的菜单栏状态项，并向选中的项目发一次点击；授权入口在系统设置和设置窗口里。
- 没有辅助功能权限时无法读取或触发状态项，应用会在引导页提示授权。
- 少数自绘状态项没有 `AXPress`：图标会变灰，点击不会触发菜单。
- 应用不发网络请求，不收集遥测；偏好保存在本机的 UserDefaults。排查时可设置 `SOULNOTCH_DEBUG=1`，日志在 `~/Library/Logs/soul-notch.log`。

## 从源码构建

需要 macOS 14 或更高版本、支持 Swift 6 的 Xcode 或 Command Line Tools、Node.js 24。以下命令从克隆仓库开始，在 Mac 上生成本机架构的应用。

```bash
git clone https://github.com/aeeo/soul-notch.git
cd soul-notch
swift test
bash scripts/build-app.sh
open build/SoulNotch.app
```

构建脚本会在本机签名。找不到本地签名身份时使用 ad-hoc 签名，重新构建后可能需要重新授权。

`swift run soul-notch status`、`hidden`、`open` 等 CLI 子命令可以直接查看与触发状态项；`--help` 查看全部用法。

## 反馈与许可

欢迎把使用场景和想要的功能发到 [hearhear@foxmail.com](mailto:hearhear@foxmail.com)，我们会在当天答复。提交问题时请注明 macOS 版本，并移除日志中的个人信息。

本项目以 [GNU AGPL v3.0 only](LICENSE)（`AGPL-3.0-only`）发布。Copyright © 2026 aeeo。

保留[原有 MIT 许可声明](licenses/Original-MIT.txt)。
