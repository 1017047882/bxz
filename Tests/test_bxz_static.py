#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""bxz 静态验收测试（红测先行）。

覆盖用户 1:1 验收点：
  A. 参照 tvbox-silicon 的 iOS 10 构建配置（ObjC + 命令行 clang + minOS 10.3 + IPA 组装）
  B. iPad 本机 App 自动扫描 Documents 目录中的 IPA
  C. 安装：解包 → 补 plist 平台键 → chown → ldid 伪签名 → uicache → respring
  D. 卸载：确认弹窗 → 删除 .app → uicache → respring，默认不删数据容器
  E. 越狱 root 权限守卫与 PC 侧自安装脚本
"""
import os
import plistlib
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(rel):
    with open(os.path.join(ROOT, rel), "r", encoding="utf-8", errors="replace") as f:
        return f.read()


def exists(rel):
    return os.path.exists(os.path.join(ROOT, rel))


class BxzLayoutTests(unittest.TestCase):
    EXPECTED = [
        "README.md",
        ".gitignore",
        "App/ObjC/Info.plist",
        "App/ObjC/main.m",
        "App/ObjC/BXZProcess.h", "App/ObjC/BXZProcess.m",
        "App/ObjC/BXZPaths.h", "App/ObjC/BXZPaths.m",
        "App/ObjC/BXZArchive.h", "App/ObjC/BXZArchive.m",
        "App/ObjC/BXZIpaItem.h", "App/ObjC/BXZIpaItem.m",
        "App/ObjC/BXZPlistPatcher.h", "App/ObjC/BXZPlistPatcher.m",
        "App/ObjC/BXZInstaller.h", "App/ObjC/BXZInstaller.m",
        "App/ObjC/BXZUninstaller.h", "App/ObjC/BXZUninstaller.m",
        "App/ObjC/BXZManifest.h", "App/ObjC/BXZManifest.m",
        "App/ObjC/BXZSettings.h", "App/ObjC/BXZSettings.m",
        "App/ObjC/BXZIpaListViewController.h", "App/ObjC/BXZIpaListViewController.m",
        "App/ObjC/BXZInstalledViewController.h", "App/ObjC/BXZInstalledViewController.m",
        "App/ObjC/BXZSettingsViewController.h", "App/ObjC/BXZSettingsViewController.m",
        "Scripts/package-ios10.sh",
        "Scripts/install-on-device.py",
        "Scripts/test-core.sh",
        "Tests/BxzCoreSmoke/main.m",
        ".github/workflows/ios10-build.yml",
        "Docs/DESIGN.md",
        "Docs/ACCEPTANCE.md",
    ]

    def test_all_expected_files_present(self):
        missing = [p for p in self.EXPECTED if not exists(p)]
        self.assertEqual(missing, [], "缺少文件: %s" % missing)

    def test_no_swift_sources(self):
        found = []
        for base, _dirs, files in os.walk(os.path.join(ROOT, "App")):
            found += [os.path.join(base, f) for f in files if f.endswith(".swift")]
        self.assertEqual(found, [], "iOS 10 路线应为纯 ObjC，发现 Swift: %s" % found)


class BxzInfoPlistTests(unittest.TestCase):
    def test_plist_contract(self):
        with open(os.path.join(ROOT, "App/ObjC/Info.plist"), "rb") as f:
            p = plistlib.load(f)
        self.assertEqual(p["CFBundleIdentifier"], "com.bxz.ipamanager")
        self.assertEqual(p["CFBundleExecutable"], "BxzIpaManager")
        self.assertEqual(p["MinimumOSVersion"], "10.3")
        self.assertEqual(p["CFBundlePackageType"], "APPL")
        self.assertIn("CFBundleSupportedPlatforms", p)
        self.assertIn("iPhoneOS", p["CFBundleSupportedPlatforms"])
        self.assertEqual(p["DTPlatformName"], "iphoneos")
        self.assertTrue(len(p.get("UIDeviceFamily", [])) >= 1)
        self.assertTrue(p.get("LSRequiresIPhoneOS"))


class BxzBuildContractTests(unittest.TestCase):
    def test_build_script_contract(self):
        s = read("Scripts/package-ios10.sh")
        self.assertIn("-miphoneos-version-min=10.3", s)
        self.assertIn("xcrun -sdk iphoneos clang", s)
        self.assertIn("-lz", s)
        self.assertNotIn("-larchive", s)
        self.assertIn("zip -qry", s)
        self.assertIn("BxzIpaManager-ios10-unsigned.ipa", s)
        self.assertIn("vtool -show", s)
        self.assertIn("plutil -lint", s)

    def test_workflow_contract(self):
        w = read(".github/workflows/ios10-build.yml")
        self.assertIn("workflow_dispatch", w)
        self.assertIn("runs-on: macos-15", w)
        self.assertIn("Scripts/package-ios10.sh", w)
        self.assertIn("upload-artifact", w)

    def test_core_smoke_script(self):
        s = read("Scripts/test-core.sh")
        self.assertIn("clang", s)
        self.assertIn("BxzCoreSmoke", s)
        self.assertIn("-framework Foundation", s)


class BxzFeatureTests(unittest.TestCase):
    def test_archive_uses_self_contained_zip_no_libarchive(self):
        # 真机 iOS 10.3 闪退根因：libarchive.2.dylib 符号与 SDK 18 tbd 不一致，
        # 改为自解析 ZIP + zlib raw-inflate，不得再出现 libarchive 符号依赖。
        m = read("App/ObjC/BXZArchive.m")
        build = read("Scripts/package-ios10.sh")
        for token in ("inflateInit2", "inflate", "MAX_WBITS", "BXZ_SIG_EOCD", "BXZ_SIG_CDHDR"):
            self.assertIn(token, m, "自包含 ZIP 解析缺少 %s" % token)
        self.assertNotIn("-larchive", build, "打包脚本不得再链接 libarchive")
        self.assertIn("-lz", build, "打包脚本应链接系统 zlib")
        self.assertNotIn("archive_read_", m, "不得再引用 libarchive 符号")

    def test_scanner_auto_scan_documents(self):
        s = read("App/ObjC/BXZIpaListViewController.m")
        self.assertIn("/var/mobile/Documents", read("App/ObjC/BXZPaths.m"))
        self.assertIn("NSTimer", s)
        self.assertIn("ipa", s.lower())

    def test_install_pipeline_sequence(self):
        s = read("App/ObjC/BXZInstaller.m")
        for token in ("ldid -S", "uicache -a", "killall SpringBoard", "chown -R root:wheel"):
            self.assertIn(token, s, "安装链缺少 %s" % token)
        pos_chown = s.find("chown -R root:wheel")
        pos_ldid = s.find("ldid -S")
        pos_uicache = s.find("uicache -a")
        self.assertLess(pos_chown, pos_ldid)
        self.assertLess(pos_ldid, pos_uicache)

    def test_plist_patcher_platform_keys(self):
        s = read("App/ObjC/BXZPlistPatcher.m")
        for key in ("CFBundleSupportedPlatforms", "DTPlatformName", "UIDeviceFamily"):
            self.assertIn(key, s)

    def test_uninstall_safety(self):
        u = read("App/ObjC/BXZUninstaller.m")
        v = read("App/ObjC/BXZInstalledViewController.m")
        self.assertIn("UIAlertActionStyleDestructive", v)
        self.assertIn("com.apple.", u)
        self.assertIn("uicache -a", u)
        st = read("App/ObjC/BXZSettings.m")
        self.assertIn("deleteDataOnUninstall", st)
        self.assertIn("@NO", st)

    def test_uninstall_progress_and_system_filter(self):
        u = read("App/ObjC/BXZUninstaller.m")
        uh = read("App/ObjC/BXZUninstaller.h")
        v = read("App/ObjC/BXZInstalledViewController.m")
        # 卸载带进度回调，respring 交给 UI 层延后
        self.assertIn("progress:(void (^)(NSString *line))progress", uh)
        self.assertIn("respring:(BOOL)respring", uh)
        self.assertIn("say(@\"正在移除应用包", u)
        self.assertIn("say(@\"正在刷新图标缓存", u)
        self.assertIn("doRespring &&", u)
        self.assertIn("正在卸载", v)              # UI 进度 Alert
        self.assertIn("respring:NO", v)           # UI 层不立即 respring
        # 系统应用被过滤，不再显示 🔒
        self.assertIn("if (app.systemApp) continue;", v)
        self.assertNotIn("🔒", v)

    def test_ipa_delete_action(self):
        v = read("App/ObjC/BXZIpaListViewController.m")
        self.assertIn("删除 IPA 文件", v)
        self.assertIn("confirmDeleteItem:", v)
        self.assertIn("removeItemAtPath", v)
        self.assertIn("[self scanNow]", v)

    def test_root_privilege_guard(self):
        m = read("App/ObjC/main.m")
        self.assertIn("setuid(0)", m)
        self.assertIn("getuid()", m)

    def test_pc_install_helper(self):
        s = read("Scripts/install-on-device.py")
        for token in ("zipfile", "plistlib", "paramiko", "ldid", "chmod 4755",
                      "uicache -a", "192.168.0.101"):
            self.assertIn(token, s, "自安装脚本缺少 %s" % token)

    def test_docs_and_acceptance_matrix(self):
        self.assertIn("1:1", read("Docs/ACCEPTANCE.md"))
        self.assertIn("Documents", read("Docs/DESIGN.md"))
        self.assertIn("IPA", read("README.md"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
