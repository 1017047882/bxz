#!/bin/bash
# 构建 bxz IPA 管理器（iOS 10.3 / iPad mini 2，未签名 IPA）
# 用法：bash Scripts/package-ios10.sh   （需 macOS + Xcode + iPhoneOS SDK）
#
# 构建路线参照 tvbox-silicon：新 SDK 命令行 clang -miphoneos-version-min=10.3
# 直接编译，手工组装 .app 与 IPA，绕开 Xcode 对低 deployment target 的 clamp。
# 主体语言 Objective-C（Swift 运行时在 iOS 10.3 上传递依赖不确定，不采用）。
# 不链接 libarchive：iOS 10.3 的 libarchive.2.dylib 导出符号与 Xcode 16 SDK 的
# libarchive.tbd 不一致（真机 DYLD: Symbol not found: _archive_read_support_filter_all）。
# 改为自包含 ZIP 解析（BXZArchive.m）+ 系统 libz raw-inflate，ABI 稳定。

set -euo pipefail
cd "$(dirname "$0")/.."

ROOT="$(pwd)"
BUILD="$ROOT/build/ios10"
REPORT="$BUILD/report.md"
MIN_OS="10.3"
APP_NAME="BxzIpaManager"
BUNDLE_ID="com.bxz.ipamanager"

rm -rf "$BUILD"
mkdir -p "$BUILD"

{
  echo '# bxz IPA 管理器 构建报告（iOS 10.3）'
  echo
  echo "- Xcode: $(xcodebuild -version 2>/dev/null | head -1 || true)"
  echo "- iPhoneOS SDK: $(xcrun -sdk iphoneos --show-sdk-version)"
  echo "- 编译目标: arm64-apple-ios${MIN_OS}"
  echo "- Bundle ID: ${BUNDLE_ID}"
  echo
} > "$REPORT"

minos_block() {
  vtool -show "$1" 2>&1 | grep -A4 -E 'LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION' || echo '(未找到 minOS 记录)'
}

# ---------- 校验 Info.plist ----------
echo "==> 校验 Info.plist"
plutil -lint App/ObjC/Info.plist > /dev/null

# ---------- 编译 ObjC 主程序 ----------
echo "==> 编译 ObjC 主程序（${MIN_OS}）"
P1_SOURCES=$(ls App/ObjC/*.m)
xcrun -sdk iphoneos clang -fobjc-arc -miphoneos-version-min="${MIN_OS}" \
  -framework UIKit -framework Foundation -lz \
  ${P1_SOURCES} -o "$BUILD/${APP_NAME}"

APP_DIR="$BUILD/${APP_NAME}.app"
mkdir -p "$APP_DIR"
cp "$BUILD/${APP_NAME}" "$APP_DIR/${APP_NAME}"
cp App/ObjC/Info.plist "$APP_DIR/Info.plist"
printf 'APPL????' > "$APP_DIR/PkgInfo"
plutil -lint "$APP_DIR/Info.plist" > /dev/null

{
  echo '## 编译产物'
  echo "- 产物 minOS 记录："
  echo '```text'
  minos_block "$APP_DIR/${APP_NAME}"
  echo '```'
  echo '- 动态依赖（otool -L，应全为系统库）：'
  echo '```text'
  otool -L "$APP_DIR/${APP_NAME}" | sed 's/^\t//' || echo '(读取失败)'
  echo '```'
} >> "$REPORT"

# ---------- 打包未签名 IPA ----------
echo "==> 打包未签名 IPA"
mkdir -p "$BUILD/ipa/Payload"
cp -R "$APP_DIR" "$BUILD/ipa/Payload/"
( cd "$BUILD/ipa" && zip -qry "$BUILD/BxzIpaManager-ios10-unsigned.ipa" Payload )

{
  echo
  echo '## 交付物'
  echo '- BxzIpaManager-ios10-unsigned.ipa：bxz IPA 管理器（未签名）'
  echo
  echo '## 真机安装（iPad mini 2 / iOS 10.3.3）'
  echo '1. 用 PC 侧 Scripts/install-on-device.py 走免签通道安装（解包 → 补 plist → SFTP → chown → ldid -S → uicache -a → respring）。'
  echo '2. 主二进制必须 chown root:wheel 并 chmod 4755，App 内 setuid(0) 才能取得 root 权限。'
  echo '3. 打开 App →「IPA 包」Tab，自动扫描 /var/mobile/Documents 下的 IPA。'
  echo '4. 点 IPA →「安装此 IPA」；「已安装」Tab 点应用 →「卸载」。'
} >> "$REPORT"

echo "==> 完成"
ls -la "$BUILD"/*.ipa
