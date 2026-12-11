#!/bin/bash
# 用 swiftc 手工拼出 "Finder Helper.app"（内含 FinderHelperExtension.appex），不依赖 Xcode 工程。
# 只有在没装 Xcode 时才需要它（make install-swiftc）。默认构建走 Xcode：scripts/build.sh
# 用法: scripts/build-swiftc.sh [输出目录]
set -euo pipefail

OUT="$(mkdir -p "${1:-build}" && cd "${1:-build}" && pwd)"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Finder Helper"
EXT_NAME="FinderHelperExtension"
APP="$OUT/$APP_NAME.app"
EXT="$APP/Contents/PlugIns/$EXT_NAME.appex"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TARGET="$(uname -m)-apple-macos14.0"
CODESIGN_ID="${CODESIGN_ID:--}"   # 默认 ad-hoc（"Sign to Run Locally"）

echo "==> 编译（$(uname -m)，SDK $(basename "$SDK")）"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" \
         "$EXT/Contents/MacOS" "$EXT/Contents/Resources"

cp Resources/App-Info.plist "$APP/Contents/Info.plist"
cp Resources/Extension-Info.plist "$EXT/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
for lproj in Resources/*.lproj; do
  [ -d "$lproj" ] || continue
  cp -R "$lproj" "$APP/Contents/Resources/"
  cp -R "$lproj" "$EXT/Contents/Resources/"
done

COMMON_FLAGS=(-swift-version 5 -O -sdk "$SDK" -target "$TARGET")

# Finder Sync 扩展：入口点是 Foundation 的 _NSExtensionMain，不是自己的 main。
xcrun swiftc "${COMMON_FLAGS[@]}" \
  -module-name "$EXT_NAME" -parse-as-library -application-extension \
  -framework Cocoa -framework FinderSync \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/FinderHelperExtension/*.swift Sources/Shared/*.swift \
  -o "$EXT/Contents/MacOS/$EXT_NAME"

# 主程序：普通 Cocoa App。
xcrun swiftc "${COMMON_FLAGS[@]}" \
  -module-name FinderHelper -framework Cocoa \
  Sources/FinderHelper/*.swift Sources/Shared/*.swift \
  -o "$APP/Contents/MacOS/FinderHelper"

echo "==> 签名（$CODESIGN_ID）"
# 扩展必须沙盒；主程序不沙盒（要往任意目录写缩放后的图片）。
codesign --force -s "$CODESIGN_ID" --entitlements Resources/Extension.entitlements "$EXT" \
  2> >(grep -v "replacing existing signature" >&2)
codesign --force -s "$CODESIGN_ID" "$APP" \
  2> >(grep -v "replacing existing signature" >&2)
codesign --verify --deep --strict "$APP"

echo "==> 完成: $APP"
