#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""后半段收尾：等网络 → 查最新 CI run → 下载 IPA → 装 iPad → 启动验证。

CI 已由 finish-ui-update.py 触发（workflow_dispatch），本脚本不再重复触发。
网络中断时持续重试，恢复后自动完成。
"""
import importlib.util
import os
import sys
import time
import warnings
import zipfile
import plistlib
import tempfile
import shutil

warnings.filterwarnings("ignore")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IPAD_HOST = "192.168.0.102"


def log(msg):
    print("[%s] %s" % (time.strftime("%H:%M:%S"), msg), flush=True)


def load_dispatch():
    spec = importlib.util.spec_from_file_location("db", os.path.join(ROOT, "Scripts", "dispatch-build.py"))
    db = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(db)
    return db


def api_retry(fn, desc, max_wait=1200):
    """网络中断时持续重试一个 API 调用，直到成功或超时。"""
    end = time.time() + max_wait
    attempt = 0
    while time.time() < end:
        try:
            return fn()
        except Exception as e:
            attempt += 1
            if attempt % 5 == 1:
                log("%s 重试 #%d: %s" % (desc, attempt, str(e)[:70]))
            time.sleep(20)
    raise TimeoutError(desc + " 超时")


def download_with_retry(db, gh, rid, outdir):
    def do():
        db.download_artifacts(gh, rid, outdir)
        ipa = os.path.join(outdir, "BxzIpaManager-ios10-unsigned.ipa")
        if not os.path.exists(ipa) or os.path.getsize(ipa) < 1000:
            raise RuntimeError("IPA 未下载完整")
        return True
    return api_retry(do, "下载 artifact")


def install_to_ipad():
    import paramiko
    ipa = os.path.join(ROOT, "build", "ios10", "BxzIpaManager-ios10-unsigned.ipa")
    if not os.path.exists(ipa):
        log("IPA 不存在: " + ipa)
        return False
    work = tempfile.mkdtemp(prefix="bxz-ui-reinstall-")
    try:
        with zipfile.ZipFile(ipa) as z:
            z.extractall(work)
        app = None
        for r, _, files in os.walk(os.path.join(work, "Payload")):
            if "Info.plist" in files and r.endswith(".app"):
                app = r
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

        import socket
        sock = socket.create_connection((IPAD_HOST, 22), timeout=10)
        sock.close()
        cli = paramiko.SSHClient()
        cli.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        cli.connect(IPAD_HOST, 22, "root", "alpine", timeout=20,
                    allow_agent=False, look_for_keys=False)

        def run(c, t=60):
            i, o, e = cli.exec_command(c, timeout=t)
            rc = o.channel.recv_exit_status()
            log("  $ %s -> %d" % (c[:55], rc))
            return rc

        # 删除旧崩溃日志作为基线，便于验证新版本是否还闪退
        run("rm -f /var/mobile/Library/Logs/CrashReporter/BxzIpaManager-*.ips")
        # 关键：先杀驻留的旧进程，否则 rm -rf 换 bundle 后
        # SpringBoard 唤醒的是旧进程，点击图标会"无响应"
        run("killall -9 BxzIpaManager 2>/dev/null; true")
        sftp = cli.open_sftp()
        run("rm -rf " + target)
        run("mkdir -p " + target)
        for r, _, files in os.walk(app):
            rel = os.path.relpath(r, app)
            rd = target if rel == "." else target + "/" + rel.replace(os.sep, "/")
            if rel != ".":
                run("mkdir -p " + rd)
            for fn in files:
                sftp.put(os.path.join(r, fn), rd + "/" + fn)
        sftp.close()
        b = target + "/" + exe
        run("chown -R root:wheel " + target)
        run("chmod -R 755 " + target)
        run("chmod 4755 " + b)
        run("ldid -S " + b)
        run("/usr/bin/uicache -a")   # 触发 respring，可能断连
        try:
            cli.close()
        except Exception:
            pass
        log("安装完成（uicache 后断连属正常 respring）")
        return True
    except Exception as e:
        log("安装异常: " + str(e))
        return False
    finally:
        shutil.rmtree(work, ignore_errors=True)


def verify_launch():
    """respring 后等 SSH 恢复，uiopen 启动，检查是否有新崩溃日志。"""
    import paramiko
    import socket
    time.sleep(15)  # 等 respring 完成
    cli = None
    for i in range(30):
        try:
            s = socket.create_connection((IPAD_HOST, 22), timeout=8)
            s.close()
            cli = paramiko.SSHClient()
            cli.set_missing_host_key_policy(paramiko.AutoAddPolicy())
            cli.connect(IPAD_HOST, 22, "root", "alpine", timeout=15,
                        allow_agent=False, look_for_keys=False)
            break
        except Exception:
            time.sleep(8)
    if not cli:
        log("SSH 恢复超时，跳过自动启动验证")
        return
    try:
        def run(c):
            i, o, e = cli.exec_command(c, timeout=20)
            return o.read().decode("utf-8", "replace")
        run("/usr/bin/uiopen /Applications/BxzIpaManager.app")
        time.sleep(6)
        crashes = run("ls /var/mobile/Library/Logs/CrashReporter/BxzIpaManager-*.ips 2>/dev/null")
        log("启动后新崩溃日志: " + (crashes.strip() or "(无)"))
        log("请在 iPad 手动点图标验证 3 项 UI 改进")
    finally:
        cli.close()


def main():
    db = load_dispatch()
    token = db.get_token()
    gh = db.GitHub(token, db.make_opener(None), timeout=25)
    outdir = os.path.join(ROOT, "build", "ios10")

    # 1) 等网络恢复，查最新 CI run（不重复触发）
    log("等待网络恢复，查询最新 CI run…")
    run = api_retry(lambda: db.latest_run(gh), "查询 run")
    rid = run["id"]
    log("找到 run #%s id=%s status=%s conclusion=%s" %
        (run["run_number"], rid, run.get("status"), run.get("conclusion")))

    # 2) 等构建完成
    def wait_done():
        r = gh.request("GET", f"/repos/{db.REPO}/actions/runs/{rid}")
        if r.get("status") == "completed":
            return r
        return None
    final = api_retry(wait_done, "等待构建完成")
    log("构建结束 conclusion=%s" % final.get("conclusion"))
    if final.get("conclusion") != "success":
        log("构建失败，中止")
        return 1

    # 3) 下载
    download_with_retry(db, gh, rid, outdir)

    # 4) 装 iPad + 启动验证
    if not install_to_ipad():
        return 1
    verify_launch()
    log("=== 全部完成 ===")
    return 0


if __name__ == "__main__":
    sys.exit(main())
