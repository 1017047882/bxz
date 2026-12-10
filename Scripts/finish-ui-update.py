#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""一键收尾：等待网络恢复 → 推送 UI 改进 → 触发 CI → 下载 IPA → 装到 iPad → 启动验证。

对应 3 个 UI 需求（提交 15c5316）：
  1) 卸载进度反馈  2) 已安装过滤系统应用  3) IPA 安装包删除

当出口网络中断时本脚本会持续重试（每 30s），网络一恢复即自动完成全流程。
用法：python Scripts/finish-ui-update.py
"""
import importlib.util
import os
import subprocess
import sys
import time
import warnings

warnings.filterwarnings("ignore")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IPAD_HOST = "192.168.0.100"
NO_PROXY_ENV = {k: v for k, v in os.environ.items()
                if k.lower() not in ("http_proxy", "https_proxy", "http_proxy", "https_proxy")}


def log(msg):
    print("[%s] %s" % (time.strftime("%H:%M:%S"), msg), flush=True)


def load_dispatch():
    spec = importlib.util.spec_from_file_location("db", os.path.join(ROOT, "Scripts", "dispatch-build.py"))
    db = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(db)
    return db


def git_push():
    """重试推送，直到成功。"""
    for i in range(1, 100):
        p = subprocess.run(["git", "push", "origin", "main"], cwd=ROOT,
                           env=NO_PROXY_ENV, capture_output=True, text=True, timeout=90)
        if p.returncode == 0:
            log("推送成功: " + p.stderr.strip().splitlines()[-1] if p.stderr.strip() else "推送成功")
            return True
        log("push 尝试 %d 失败: %s" % (i, p.stderr.strip().splitlines()[-1][:100] if p.stderr.strip() else "?"))
        time.sleep(30)
    return False


def wait_build_and_download(db, gh):
    """触发构建，轮询直到完成，下载 artifact 到 build/ios10/。"""
    db.dispatch(gh)
    time.sleep(10)
    run = db.latest_run(gh)
    if not run:
        log("未找到触发的 run")
        return False
    rid, outdir = run["id"], os.path.join(ROOT, "build", "ios10")
    log("跟踪 run #%s id=%s" % (run["run_number"], rid))
    end = time.time() + 900
    last = None
    while time.time() < end:
        try:
            r = gh.request("GET", f"/repos/{db.REPO}/actions/runs/{rid}")
        except Exception as e:
            log("状态查询重试: " + str(e)[:80])
            time.sleep(20)
            continue
        s, c = r.get("status"), r.get("conclusion")
        if s != last:
            log("status=%s conclusion=%s" % (s, c))
            last = s
        if s == "completed":
            if c == "success":
                db.download_artifacts(gh, rid, outdir)
                log("IPA 已下载到 " + outdir)
                return True
            log("构建失败: " + str(c))
            return False
        time.sleep(20)
    return False


def install_to_ipad():
    """用分步 SFTP 把 IPA 装到 iPad（uicache -a 后容断）。"""
    import paramiko
    import zipfile
    import plistlib
    import tempfile
    import shutil

    ipa = os.path.join(ROOT, "build", "ios10", "BxzIpaManager-ios10-unsigned.ipa")
    if not os.path.exists(ipa):
        log("IPA 不存在: " + ipa)
        return False
    work = tempfile.mkdtemp(prefix="bxz-ui-reinstall-")
    try:
        with zipfile.ZipFile(ipa) as z:
            z.extractall(work)
        app = None
        for root, _, files in os.walk(os.path.join(work, "Payload")):
            if "Info.plist" in files and root.endswith(".app"):
                app = root
                break
        if not app:
            log("IPA 中未找到 .app")
            return False
        ipath = os.path.join(app, "Info.plist")
        with open(ipath, "rb") as f:
            info = plistlib.load(f)
        info["CFBundleSupportedPlatforms"] = ["iPhoneOS"]
        info["DTPlatformName"] = "iphoneos"
        fam = info.get("UIDeviceFamily", [])
        for v in (1, 2):
            if v not in fam:
                fam.append(v)
        info["UIDeviceFamily"] = fam
        info["LSRequiresIPhoneOS"] = True
        with open(ipath, "wb") as f:
            plistlib.dump(info, f)
        exe = info.get("CFBundleExecutable", "")
        target = "/Applications/" + os.path.basename(app)

        cli = paramiko.SSHClient()
        cli.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        cli.connect(IPAD_HOST, 22, "root", "alpine", timeout=20,
                    allow_agent=False, look_for_keys=False)

        def run(c, t=60):
            i, o, e = cli.exec_command(c, timeout=t)
            rc = o.channel.recv_exit_status()
            log("  $ %s -> %d" % (c[:50], rc))
            return rc

        sftp = cli.open_sftp()
        run("rm -rf " + target)
        run("mkdir -p " + target)
        for root, _, files in os.walk(app):
            rel = os.path.relpath(root, app)
            rd = target if rel == "." else target + "/" + rel.replace(os.sep, "/")
            if rel != ".":
                run("mkdir -p " + rd)
            for fn in files:
                sftp.put(os.path.join(root, fn), rd + "/" + fn)
        sftp.close()
        b = target + "/" + exe
        run("chown -R root:wheel " + target)
        run("chmod -R 755 " + target)
        run("chmod 4755 " + b)
        run("ldid -S " + b)
        run("/usr/bin/uicache -a")   # 可能触发 respring 断连，容断
        try:
            cli.close()
        except Exception:
            pass
        log("安装流程执行完毕（若 uicache 后断连属正常 respring）")
        return True
    except Exception as e:
        log("安装异常: " + str(e))
        return False
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    db = load_dispatch()
    token = db.get_token()
    if not token:
        log("无 GitHub token")
        return 1
    gh = db.GitHub(token, db.make_opener(None), timeout=25)

    # 1) 等网络 + 推送
    if not git_push():
        log("推送最终失败")
        return 1

    # 2) 触发构建 + 下载
    if not wait_build_and_download(db, gh):
        log("构建/下载失败")
        return 1

    # 3) 装到 iPad
    if not install_to_ipad():
        log("安装失败")
        return 1

    log("=== 全部完成：请在 iPad 手动点图标验证 3 项 UI 改进 ===")
    return 0


if __name__ == "__main__":
    sys.exit(main())
