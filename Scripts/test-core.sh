#!/bin/bash
# 宿主原生冒烟：编译并运行 BXZArchive/BXZPlistPatcher/BXZPaths 的纯逻辑测试。
# 在 macOS runner 上运行（clang + Foundation），不需要 iOS SDK / UIKit。
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD="build/host-smoke"
rm -rf "$BUILD"
mkdir -p "$BUILD"

echo "==> 编译核心逻辑冒烟（宿主 Foundation）"
clang -fobjc-arc -framework Foundation \
  -IApp/ObjC \
  Tests/BxzCoreSmoke/main.m \
  App/ObjC/BXZPaths.m \
  App/ObjC/BXZSettings.m \
  App/ObjC/BXZManifest.m \
  App/ObjC/BXZPlistPatcher.m \
  App/ObjC/BXZIpaItem.m \
  -o "$BUILD/bxz_core_smoke"

echo "==> 运行冒烟"
"$BUILD/bxz_core_smoke"
