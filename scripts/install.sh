#!/bin/bash
# 安装到 ~/Applications 并启用访达扩展。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EXT_ID="local.finderhelper.extension"
DEST="${DEST:-$HOME/Applications}"
APP_NAME="Finder Helper"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# 在仓库外面构建，免得 macOS 把仓库里的副本也注册成一份扩展（菜单会重复）。
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
"$ROOT/${BUILD_SCRIPT:-scripts/build.sh}" "$WORK"

INSTALLED="$DEST/$APP_NAME.app"
mkdir -p "$DEST"

echo "==> 安装到 $INSTALLED"
pkill -f "FinderHelperExtension.appex" 2>/dev/null || true
pkill -f "Finder Helper.app/Contents/MacOS/FinderHelper" 2>/dev/null || true
rm -rf "$INSTALLED"
cp -R "$WORK/$APP_NAME.app" "$INSTALLED"
xattr -dr com.apple.quarantine "$INSTALLED" 2>/dev/null || true

"$LSREGISTER" -f "$INSTALLED"

echo "==> 注册并启用访达扩展"
finder_copies() {
  # Finder 自己拉起来的扩展进程。别的 App 的打开/保存面板里也会有，不算。
  launchctl print "pid/$(pgrep -xU "$UID" Finder)" 2>/dev/null |
    grep -cE "^[[:space:]]+[1-9][0-9]*[[:space:]]+-[[:space:]]+$EXT_ID\.[0-9A-F-]+$" || true
}

for _ in 1 2 3 4 5; do
  pluginkit -a "$INSTALLED/Contents/PlugIns/FinderHelperExtension.appex" 2>/dev/null || true
  pluginkit -e use -i "$EXT_ID" 2>/dev/null || true
  sleep 1
  if pluginkit -m -p com.apple.FinderSync 2>/dev/null | grep -q "^+.*$EXT_ID"; then
    # 刚装完时 Finder 可能把扩展起两份（菜单项会重复），重启到只剩一份。
    for _ in 1 2 3 4 5; do
      copies="$(finder_copies)"
      if [ "${copies:-0}" -le 1 ]; then break; fi
      pkill -f "FinderHelperExtension.appex" 2>/dev/null || true
      sleep 1
      pluginkit -e use -i "$EXT_ID" 2>/dev/null || true
      sleep 1
    done
    echo "✅ 已启用。现在去 Finder 里右键试试。"
    echo "   设置界面: open \"$INSTALLED\""
    exit 0
  fi
done

echo "⚠️  已安装，但 macOS 没自动启用扩展。请手动打开：" >&2
echo "   系统设置 → 通用 → 登录项与扩展 → 访达扩展 → 勾选 Finder Helper" >&2
echo "   然后运行: open \"$INSTALLED\"" >&2
exit 1
