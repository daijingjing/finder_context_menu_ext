#!/bin/bash
# 编译并运行缩放逻辑的自动化测试（不需要 GUI、不需要 Xcode）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

SDK="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -swift-version 5 -sdk "$SDK" -target "$(uname -m)-apple-macos14.0" \
  -framework CoreGraphics -framework ImageIO \
  Tests/main.swift Sources/Shared/*.swift \
  -o "$OUT/resize_test"

"$OUT/resize_test"
