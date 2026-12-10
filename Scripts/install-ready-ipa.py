#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""从本地已验证的 UI 改进版 IPA 安装到 iPad 并启动验证。

不查 CI、不下载（IPA 已就绪于 build/ios10/）。复用 finish-ui-install.py 的
安装与启动验证逻辑。前置条件：iPad SSH 192.168.0.100:22 可达（root/alpine）。
"""
import importlib.util
import os
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def log(m):
    print("[%s] %s" % (time.strftime("%H:%M:%S"), m), flush=True)


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def main():
    fiu = load("fiu", os.path.join(ROOT, "Scripts", "finish-ui-install.py"))
    ipa = os.path.join(ROOT, "build", "ios10", "BxzIpaManager-ios10-unsigned.ipa")
    if not os.path.exists(ipa):
        log("IPA 不存在: " + ipa)
        return 1
    log("待装 IPA: %s (%d bytes)" % (ipa, os.path.getsize(ipa)))
    if not fiu.install_to_ipad():
        log("安装失败 —— 多为 iPad SSH 未就绪（22 端口拒绝连接）")
        return 1
    fiu.verify_launch()
    log("=== 完成 ===")
    return 0


if __name__ == "__main__":
    sys.exit(main())
