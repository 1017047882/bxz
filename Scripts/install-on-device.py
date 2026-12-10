# -*- coding: utf-8 -*-
"""PC 侧免签安装助手：把 bxz IPA 管理器装到越狱 iPad（iOS 10.3.3）。

流程完全参照 mini/ipad-file-service 已验证的手动免签通道：
  PC 解包 → 补 plist 平台键 → SFTP 上传 .app → chown root:wheel 755
  → chmod 4755 主二进制（使 setuid(0) 生效）→ ldid -S → uicache -a → respring

用法（需 paramiko，iPad SSH 开启、root/alpine）：
  python Scripts/install-on-device.py <ipa路径> [--host 192.168.0.101] [--port 22]
"""
import argparse
import os
import plistlib
import shutil
import sys
import tempfile
import zipfile

DEFAULT_HOST = "192.168.0.101"
DEFAULT_USER = "root"
DEFAULT_PASS = "alpine"
TARGET_DIR = "/Applications"


def find_app(payload_dir):
    for root, _dirs, files in os.walk(payload_dir):
        if "Info.plist" in files and root.endswith(".app"):
            return root
    raise RuntimeError("IPA 中未找到 Payload/*.app/Info.plist")


def patch_info_plist(app_dir):
    info_path = os.path.join(app_dir, "Info.plist")
    with open(info_path, "rb") as f:
        info = plistlib.load(f)
    info["CFBundleSupportedPlatforms"] = ["iPhoneOS"]
    info["DTPlatformName"] = "iphoneos"
    info.setdefault("DTSDKName", "iphoneos10.3")
    fam = info.get("UIDeviceFamily", [])
    for v in (1, 2):
        if v not in fam:
            fam.append(v)
    info["UIDeviceFamily"] = fam
    info.setdefault("CFBundleInfoDictionaryVersion", "6.0")
    info.setdefault("CFBundlePackageType", "APPL")
    info["LSRequiresIPhoneOS"] = True
    with open(info_path, "wb") as f:
        plistlib.dump(info, f)
    return info.get("CFBundleExecutable", ""), info.get("CFBundleIdentifier", "")


def quote(s):
    return "'" + str(s).replace("'", "'\\''") + "'"


def main():
    ap = argparse.ArgumentParser(description="bxz IPA 管理器免签安装助手")
    ap.add_argument("ipa", help="IPA 文件路径")
    ap.add_argument("--host", default=DEFAULT_HOST)
    ap.add_argument("--port", type=int, default=22)
    ap.add_argument("--user", default=DEFAULT_USER)
    ap.add_argument("--password", default=DEFAULT_PASS)
    ap.add_argument("--no-respring", action="store_true")
    args = ap.parse_args()

    if not os.path.isfile(args.ipa):
        print("[!] IPA 不存在:", args.ipa)
        return 1
    try:
        import paramiko
    except ImportError:
        print("[!] 缺少 paramiko，请先安装：pip install paramiko")
        return 1

    work = tempfile.mkdtemp(prefix="bxz-install-")
    try:
        payload = os.path.join(work, "Payload")
        with zipfile.ZipFile(args.ipa) as zf:
            zf.extractall(work)
        app_dir = find_app(payload)
        exe, bundle_id = patch_info_plist(app_dir)
        app_name = os.path.basename(app_dir)
        target = TARGET_DIR + "/" + app_name
        print("[*] 应用:", app_name, "bundle:", bundle_id, "可执行:", exe)

        client = paramiko.SSHClient()
        client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
        print("[*] 连接", args.host, args.port)
        client.connect(args.host, port=args.port, username=args.user,
                       password=args.password, timeout=15,
                       allow_agent=False, look_for_keys=False)

        def run(cmd):
            _in, out, err = client.exec_command(cmd, timeout=120)
            o = out.read().decode("utf-8", "replace")
            e = err.read().decode("utf-8", "replace")
            code = out.channel.recv_exit_status()
            print("$", cmd)
            if o.strip():
                print(o.rstrip())
            if e.strip():
                print("[stderr]", e.rstrip())
            if code != 0:
                print("[!] 命令退出码", code)
            return code

        sftp = client.open_sftp()
        sftp.mkdir(target) if False else None
        run("mkdir -p " + quote(TARGET_DIR))
        # 上传 .app
        print("[*] 上传", app_name, "到", target)
        run("rm -rf " + quote(target))
        # 用递归 SFTP 建目录并传文件
        for root, _dirs, files in os.walk(app_dir):
            rel = os.path.relpath(root, app_dir)
            remote_dir = target if rel == "." else target + "/" + rel.replace(os.sep, "/")
            run("mkdir -p " + quote(remote_dir))
            for name in files:
                local = os.path.join(root, name)
                remote = remote_dir + "/" + name
                sftp.put(local, remote)
        sftp.close()

        binary = target + "/" + exe
        run("chown -R root:wheel " + quote(target))
        run("chmod -R 755 " + quote(target))
        # 关键：setuid 位，使 App 内 setuid(0) 能提权
        run("chmod 4755 " + quote(binary))
        run("ldid -S " + quote(binary))
        run("/usr/bin/uicache -a")
        if not args.no_respring:
            run("killall SpringBoard")
        client.close()
        print("[OK] 安装完成；若桌面未刷新请手动重启 SpringBoard。")
        return 0
    except Exception as exc:
        print("[!] 安装失败:", exc)
        return 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
