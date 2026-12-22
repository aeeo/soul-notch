#!/usr/bin/env bash
# 组装 灵魂状态栏 / SoulNotch.app。
#
# 版本号唯一事实源是 Sources/SoulNotchCore/Version.swift，这里读出来写进
# Info.plist，避免 App 显示 1.0 而报告里还是 0.1。
#
# 用法：scripts/build-app.sh [debug|release]
#
# 环境变量：
#   UNIVERSAL=1     同时构建 arm64 与 x86_64（发布包用；默认只构本机架构）
#   BUILD_NUMBER=n  覆盖 CFBundleVersion（发布流水线用提交数，保证单调递增）
#   SWIFT_FLAGS=""  追加给 swift build 的参数（例如沙箱里跑需要）
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
APP_NAME="SoulNotch"
APP="build/${APP_NAME}.app"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/SoulNotchCore/Version.swift | head -1)"
DEFAULT_BUILD_NUMBER="$(sed -n 's/.*buildNumber: String { "\([^"]*\)" }.*/\1/p' Sources/SoulNotchCore/Version.swift | head -1)"
BUILD_NUMBER="${BUILD_NUMBER:-$DEFAULT_BUILD_NUMBER}"
if [ -z "$VERSION" ]; then
  echo "error: 未能从 Version.swift 读出版本号" >&2
  exit 1
fi
if [ -z "$BUILD_NUMBER" ]; then
  BUILD_NUMBER="1"
fi

# 字符串拼接后交给 shell 分词：这里的参数都是简单 token，不含路径。
SWIFT_ARGS="-c $CONFIG --product $APP_NAME"
if [ "${UNIVERSAL:-0}" = "1" ]; then
  SWIFT_ARGS="$SWIFT_ARGS --arch arm64 --arch x86_64"
fi
if [ -n "${SWIFT_FLAGS:-}" ]; then
  SWIFT_ARGS="$SWIFT_ARGS $SWIFT_FLAGS"
fi

swift build $SWIFT_ARGS
BIN_DIR="$(swift build $SWIFT_ARGS --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.aeeo.SoulNotch</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>灵魂状态栏</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 aeeo · AGPL-3.0-only</string>
</dict>
</plist>
PLIST

# 中文显示名：Finder 与菜单栏取这里，不依赖系统语言也要显示「灵魂状态栏」。
mkdir -p "$APP/Contents/Resources/zh-Hans.lproj"
cat > "$APP/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
CFBundleDisplayName = "灵魂状态栏";
CFBundleName = "灵魂状态栏";
STRINGS

node tools/icons/mac.mjs "$APP"
node tools/mac-sign.mjs "$APP"

echo "built ${APP}（版本 ${VERSION}，构建号 ${BUILD_NUMBER}，架构 $(lipo -archs "$APP/Contents/MacOS/$APP_NAME")）"
echo "note: 签名身份见 ~/.config/soul-signing；缺身份时退回 ad-hoc，辅助功能授权会随重建失效。"
echo "run:   open $APP            （⌃⌥N 开合，⌃⌥Q 退出）"
echo "demo:  $APP/Contents/MacOS/$APP_NAME --demo   （假数据，不需要权限）"
echo "debug: $APP/Contents/MacOS/$APP_NAME --show   （真实扫描）"