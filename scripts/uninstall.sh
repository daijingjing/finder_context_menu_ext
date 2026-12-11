#!/bin/bash
# 卸载：关掉扩展、注销、删除 App。
set -euo pipefail

EXT_ID="local.finderhelper.extension"
DEST="${DEST:-$HOME/Applications}"
INSTALLED="$DEST/Finder Helper.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

pluginkit -e ignore -i "$EXT_ID" 2>/dev/null || true
pluginkit -r "$INSTALLED/Contents/PlugIns/FinderHelperExtension.appex" 2>/dev/null || true
pkill -f "FinderHelperExtension.appex" 2>/dev/null || true
pkill -f "Finder Helper.app/Contents/MacOS/FinderHelper" 2>/dev/null || true

if [ -d "$INSTALLED" ]; then
  "$LSREGISTER" -u "$INSTALLED" 2>/dev/null || true
  rm -rf "$INSTALLED"
fi

defaults delete local.finderhelper 2>/dev/null || true
echo "已卸载。"
