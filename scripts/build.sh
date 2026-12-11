#!/bin/bash
# 用 Xcode 构建 "Finder Helper.app"（内含 FinderHelperExtension.appex）。
#
# 会自动寻找 Xcode，不需要 sudo xcode-select 指向它：
#   1. $DEVELOPER_DIR
#   2. xcode-select -p 已经指向完整 Xcode
#   3. /Applications/Xcode*.app、~/Applications/Xcode*.app
#   4. Spotlight（Xcode 装在别处）
#
# 用法: scripts/build.sh [输出目录]
# 环境: CONFIG=Release|Debug  CODESIGN_ID="-"|"Developer ID Application: …"
set -euo pipefail

OUT="$(mkdir -p "${1:-build}" && cd "${1:-build}" && pwd)"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Finder Helper"        # 安装后的名字（Xcode 产物叫 FinderHelper.app，见文末说明）
SCHEME="FinderHelper"
CONFIG="${CONFIG:-Release}"
CODESIGN_ID="${CODESIGN_ID:--}" # 默认 ad-hoc（"Sign to Run Locally"）

find_developer_dir() {
  local candidate active
  if [ -n "${DEVELOPER_DIR:-}" ] && [ -x "${DEVELOPER_DIR}/usr/bin/xcodebuild" ]; then
    echo "$DEVELOPER_DIR"; return 0
  fi
  active="$(xcode-select -p 2>/dev/null || true)"
  if [ -n "$active" ] && [ -x "$active/usr/bin/xcodebuild" ]; then
    echo "$active"; return 0
  fi
  for candidate in /Applications/Xcode*.app "$HOME/Applications/Xcode"*.app; do
    if [ -x "$candidate/Contents/Developer/usr/bin/xcodebuild" ]; then
      echo "$candidate/Contents/Developer"; return 0
    fi
  done
  candidate="$(mdfind 'kMDItemCFBundleIdentifier == "com.apple.dt.Xcode"' 2>/dev/null | head -1)"
  if [ -n "$candidate" ] && [ -x "$candidate/Contents/Developer/usr/bin/xcodebuild" ]; then
    echo "$candidate/Contents/Developer"; return 0
  fi
  return 1
}

if ! DEVELOPER="$(find_developer_dir)"; then
  cat >&2 <<'MSG'
❌ 没找到 Xcode。

访达扩展要打成 .appex，用 Xcode 构建最省事。三选一：

  1. 装个 Xcode（App Store），然后直接重跑本脚本——它会自己找，不需要 sudo xcode-select；
  2. Xcode 装在别处：DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer make install
  3. 只有 Command Line Tools：make install-swiftc（用 swiftc 手工拼 bundle，功能完全一样）

MSG
  exit 1
fi

export DEVELOPER_DIR="$DEVELOPER"

if ! xcodebuild -license status >/dev/null 2>&1; then
  :
fi

echo "==> Xcode $(DEVELOPER_DIR="$DEVELOPER" xcodebuild -version 2>/dev/null | head -1)  ($DEVELOPER)"

DERIVED="$OUT/.derived"
PRODUCT="$DERIVED/Build/Products/$CONFIG/FinderHelper.app"
rm -rf "$OUT/$APP_NAME.app" "$DERIVED"

echo "==> 构建（$CONFIG, $(uname -m)）"
xcodebuild \
  -project FinderHelper.xcodeproj \
  -scheme "$SCHEME" \
  -configuration "$CONFIG" \
  -derivedDataPath "$DERIVED" \
  -destination "platform=macOS,arch=$(uname -m)" \
  -quiet \
  build \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$CODESIGN_ID" \
  DEVELOPMENT_TEAM=""

if [ ! -d "$PRODUCT" ]; then
  echo "❌ 构建结束但没找到产物: $PRODUCT" >&2
  exit 1
fi

# Xcode 的产物名是 FinderHelper.app（不建议在可执行文件名里放空格，脚本里到处要引用），
# 安装用的名字是带空格的 Finder Helper.app；bundle 移动/改名不影响签名。
echo "==> 组装: $OUT/$APP_NAME.app"
ditto "$PRODUCT" "$OUT/$APP_NAME.app"

codesign --verify --deep --strict "$OUT/$APP_NAME.app"
echo "==> 完成: $OUT/$APP_NAME.app"
