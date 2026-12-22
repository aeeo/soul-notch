# SoulNotch · 灵魂状态栏

刘海挡住了菜单栏图标？把鼠标停在刘海上，展开抽屉，点一下就能打开原来的菜单。

**macOS 14+** · [AGPL-3.0-only](LICENSE) · [灵魂软件工厂](https://soul.wamodel.com/)

[下载预览版](https://github.com/aeeo/soul-notch/releases/latest) · [从源码构建](#从源码构建) · [在线体验](https://soul.wamodel.com/#notch) · [提交需求](mailto:hearhear@foxmail.com)

[![SoulNotch 网页交互演示（示例数据）](docs/demo.gif)](https://soul.wamodel.com/#notch)

*动图取自网页演示，使用示例数据。点击图片可以亲自试用。*

## 安装

到 [Releases](https://github.com/aeeo/soul-notch/releases/latest) 下载 `SoulNotch-<版本>.zip` 或 `.dmg`（arm64 + x86_64），解压或打开后把应用拖进「应用程序」。

预览包是 ad-hoc 签名、未公证的：首次打开会被 Gatekeeper 拦下，需要到「系统设置 → 隐私与安全性」点「仍要打开」，或在 Finder 里右键 App →「打开」→「仍要打开」。升级后可能需要重新授权。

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

## 第一次使用

1. 启动后，按引导在「系统设置 → 隐私与安全性 → 辅助功能」授权。SoulNotch 用这个权限读取状态项，点击时触发它自己的菜单。
2. 将鼠标移到刘海处，或按 `⌃⌥N` 展开抽屉。每个图标下方都显示应用名称。
3. 移开鼠标或按 `Esc` 收起。最后一格可以更改快捷键和展开延迟，默认用 `⌃⌥Q` 退出。

SoulNotch 不重新排列原有图标，也不额外占用一个菜单栏位置。想先看效果，可以用模拟数据启动，无需授权。

```bash
build/SoulNotch.app/Contents/MacOS/SoulNotch --demo
```

## 反馈与许可

欢迎把使用场景和想要的功能发到 [hearhear@foxmail.com](mailto:hearhear@foxmail.com)，我们会在当天答复。提交问题时请注明 macOS 版本，并移除日志中的个人信息。

本项目以 [GNU AGPL v3.0 only](LICENSE)（`AGPL-3.0-only`）发布。Copyright © 2026 aeeo。

保留[原有 MIT 许可声明](licenses/Original-MIT.txt)。
