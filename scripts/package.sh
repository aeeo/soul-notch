#!/usr/bin/env bash
# 组装可分发产物：dist/SoulNotch-<版本>.dmg（拖入 Applications）、
# dist/SoulNotch-<版本>.zip（后续 Sparkle 更新用）与 SHA256SUMS。
#
# 只做本机签名（tools/mac-sign.mjs 的固定身份；没建身份时退回 ad-hoc）：没有
# Developer ID 时 Gatekeeper 会拦，首次打开需要在「系统设置 › 隐私与安全性」点
# 「仍要打开」。公证链路见 RELEASE.md。
#
# 用法：scripts/package.sh
# 环境变量：
#   UNIVERSAL=1        产物同时含 arm64 与 x86_64（默认 1，发布包必须是通用二进制）
#   BUILD_NUMBER=n     写入 CFBundleVersion（CI 用提交数）
#   EXPECTED_VERSION=  与 Version.swift 不一致时失败（CI 用 tag 校验）
#   SWIFT_FLAGS=""     透传给 swift build（沙箱里跑加 --disable-sandbox）
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/SoulNotchCore/Version.swift | head -1)"
if [ -z "$VERSION" ]; then
  echo "error: 未能从 Version.swift 读出版本号" >&2
  exit 1
fi
if [ -n "${EXPECTED_VERSION:-}" ] && [ "$EXPECTED_VERSION" != "$VERSION" ]; then
  echo "error: tag 版本 ${EXPECTED_VERSION} 与 Version.swift ${VERSION} 不一致" >&2
  exit 1
fi

export UNIVERSAL="${UNIVERSAL:-1}"
if [ "$UNIVERSAL" != "1" ]; then
  echo "error: 发布包必须是通用二进制，UNIVERSAL 只能是 1（当前 $UNIVERSAL）" >&2
  exit 1
fi
./scripts/build-app.sh release

APP="build/SoulNotch.app"
BIN="$APP/Contents/MacOS/SoulNotch"
if [ ! -x "$BIN" ]; then
  echo "error: $BIN 不存在" >&2
  exit 1
fi
# 两个架构分别断言：只构到一个也照样发布，是最难发现的发布事故。
ARCHS="$(lipo -archs "$BIN")"
case " $ARCHS " in
  *" arm64 "*) ;;
  *) echo "error: 产物缺 arm64：$ARCHS" >&2; exit 1 ;;
esac
case " $ARCHS " in
  *" x86_64 "*) ;;
  *) echo "error: 产物缺 x86_64：$ARCHS" >&2; exit 1 ;;
esac

rm -rf dist
mkdir -p dist

# ZIP 保留 bundle 结构与符号链接，供更新器整包替换。
ditto -c -k --sequesterRsrc --keepParent "$APP" "dist/SoulNotch-${VERSION}.zip"

# DMG 里放 App 与 /Applications 快捷方式，用户拖一下就装好。
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/SoulNotch.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create \
  -volname "Soul Notch" \
  -srcfolder "$STAGE" \
  -ov -format UDZO \
  "dist/SoulNotch-${VERSION}.dmg" >/dev/null

(
  cd dist
  shasum -a 256 ./*.dmg ./*.zip > SHA256SUMS
)

echo "packaged ${VERSION}（${ARCHS}，构建号 $(plutil -extract CFBundleVersion raw -o - "$APP/Contents/Info.plist")）"
ls -lh dist
echo "note: 本机签名，未公证；首次打开需在系统设置里放行一次。"
