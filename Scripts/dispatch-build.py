#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""触发 bxz iOS 10 构建并等待 IPA artifact 下载到本地。

参照 tvbox-silicon 的实战经验：
  - GitHub 只在默认分支(main)注册 workflow，故 ref 固定 main。
  - macos-15 runner 高峰排队 ~15 分钟后会被平台 cancelled（0 步骤、日志 BlobNotFound）；
    对策 = 发现 queued 超过阈值就自动 re-dispatch，抢到即成。
  - gh CLI 不可用，API 用 git credential fill 取 token；直连优先，失败回退 10808 代理。

用法：
  python Scripts/dispatch-build.py                       # 触发 + 等待 + 下载 IPA 到 build/ios10/
  python Scripts/dispatch-build.py --no-wait             # 只触发，不等待
  python Scripts/dispatch-build.py --proxy http://127.0.0.1:10808
  python Scripts/dispatch-build.py --run-id <id>         # 只从已有 run 下载
"""
import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
import zipfile
import io

REPO = "1017047882/bxz"
WORKFLOW = "ios10-build.yml"
REF = "main"
API = "https://api.github.com"


def get_token():
    """从 git credential manager 读取 github.com 的 token（不落盘、不打印）。"""
    try:
        p = subprocess.run(
            ["git", "credential", "fill"],
            input="protocol=https\nhost=github.com\n\n",
            capture_output=True, text=True, timeout=15
        )
        for line in p.stdout.splitlines():
            if line.startswith("password="):
                return line.split("=", 1)[1]
    except Exception:
        pass
    return os.environ.get("GITHUB_TOKEN", "")


def make_opener(proxy_url=None):
    handlers = []
    if proxy_url:
        handlers.append(urllib.request.ProxyHandler({"http": proxy_url, "https": proxy_url}))
    else:
        handlers.append(urllib.request.ProxyHandler({}))  # 强制直连，忽略环境代理
    return urllib.request.build_opener(*handlers)


class GitHub:
    def __init__(self, token, opener, timeout=25):
        self.token = token
        self.opener = opener
        self.timeout = timeout

    def request(self, method, path, body=None):
        url = API + path
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", "Bearer " + self.token)
        req.add_header("Accept", "application/vnd.github+json")
        req.add_header("X-GitHub-Api-Version", "2022-11-28")
        req.add_header("User-Agent", "bxz-dispatch")
        if data is not None:
            req.add_header("Content-Type", "application/json")
        with self.opener.open(req, timeout=self.timeout) as resp:
            raw = resp.read().decode("utf-8", "replace")
            return json.loads(raw) if raw.strip() else {}


def dispatch(gh):
    gh.request("POST", f"/repos/{REPO}/actions/workflows/{WORKFLOW}/dispatches", {"ref": REF})
    print("[*] 已触发 workflow_dispatch（ref=main）")


def latest_run(gh, since_ts=None):
    runs = gh.request("GET", f"/repos/{REPO}/actions/runs?per_page=10")["workflow_runs"]
    for r in runs:
        if r.get("name", "").startswith("bxz") and r.get("event") == "workflow_dispatch":
            return r
    return None


def run_status(gh, run_id):
    return gh.request("GET", f"/repos/{REPO}/actions/runs/{run_id}")


def wait_and_download(gh, run_id, outdir, queue_retry_sec=120, max_retry=6, poll=20):
    print(f"[*] 等待 run {run_id}（排队>{queue_retry_sec}s 会自动重新 dispatch，最多 {max_retry} 次）")
    dispatched_at = time.time()
    retries = 0
    last_status = None
    while True:
        try:
            r = run_status(gh, run_id)
        except Exception as e:
            print(f"  [!] 查询状态失败：{e}")
            time.sleep(poll)
            continue
        status = r.get("status")          # queued / in_progress / completed
        conclusion = r.get("conclusion")  # success / failure / cancelled
        if status != last_status:
            print(f"  status={status} conclusion={conclusion} created_at={r.get('created_at')}")
            last_status = status

        if status == "completed":
            if conclusion == "cancelled":
                print("  [!] run 被平台 cancelled（排队超时），将重新 dispatch")
                if retries < max_retry:
                    dispatch(gh)
                    time.sleep(10)
                    nr = latest_run(gh)
                    run_id = nr["id"] if nr else run_id
                    retries += 1
                    dispatched_at = time.time()
                    continue
                print("  [!] 重试次数用尽")
                return False
            print(f"  构建结束：conclusion={conclusion}")
            download_artifacts(gh, run_id, outdir)
            return conclusion == "success"

        if status == "queued" and (time.time() - dispatched_at) > queue_retry_sec:
            print("  [!] 排队超时，主动重新 dispatch（旧 run 可能仍排队，平台会 cancel）")
            if retries < max_retry:
                dispatch(gh)
                time.sleep(10)
                nr = latest_run(gh)
                run_id = nr["id"] if nr else run_id
                retries += 1
                dispatched_at = time.time()
            else:
                print("  [!] 重试次数用尽，继续等待当前 run")
                dispatched_at = time.time()

        time.sleep(poll)


def download_artifacts(gh, run_id, outdir):
    arts = gh.request("GET", f"/repos/{REPO}/actions/runs/{run_id}/artifacts")["artifacts"]
    if not arts:
        print("  [!] 该 run 没有 artifact")
        return
    os.makedirs(outdir, exist_ok=True)
    for a in arts:
        print(f"  [*] 下载 artifact：{a['name']} ({a.get('size',0)} bytes)")
        # GitHub 会把 archive_download_url 302 到 Azure blob（不同 host），
        # 若继续携带 Authorization 会被 Azure 以 401 拒绝。
        # 用 curl -L 但只对 api.github.com 发 token；或分步：先取 Location，再无 token 下载。
        url = a["archive_download_url"]
        redirect = urllib.request.Request(url)
        redirect.add_header("Authorization", "Bearer " + gh.token)
        redirect.add_header("User-Agent", "bxz-dispatch")

        class NoRedirect(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, req, fp, code, msg, headers, newurl):
                return None  # 不自动跟随，手动拿 Location

        blob_opener = urllib.request.build_opener(NoRedirect)
        try:
            blob_opener.open(redirect, timeout=60)
        except urllib.error.HTTPError as e:
            if e.code not in (301, 302, 303, 307, 308):
                raise
            blob_url = e.headers.get("Location")
        else:
            blob_url = None
        if not blob_url:
            raise RuntimeError("未取得 artifact 的重定向地址")

        # 到 blob host 时不带 Authorization
        dl_req = urllib.request.Request(blob_url)
        dl_req.add_header("User-Agent", "bxz-dispatch")
        with gh.opener.open(dl_req, timeout=180) as resp:
            blob = resp.read()
        with zipfile.ZipFile(io.BytesIO(blob)) as zf:
            zf.extractall(outdir)
        print(f"      解压到 {outdir}")


def main():
    ap = argparse.ArgumentParser(description="触发并等待 bxz iOS 10 构建")
    ap.add_argument("--no-wait", action="store_true")
    ap.add_argument("--proxy", help="代理 URL（默认直连；失败时手动指定如 http://127.0.0.1:10808）")
    ap.add_argument("--run-id", type=int, help="仅从已有 run 下载 artifact")
    ap.add_argument("--timeout", type=int, default=25, help="单次 API 超时秒数")
    args = ap.parse_args()

    token = get_token()
    if not token:
        print("[!] 未找到 GitHub token（git credential fill 为空，且无 GITHUB_TOKEN 环境变量）")
        return 1

    gh = GitHub(token, make_opener(args.proxy), timeout=args.timeout)
    outdir = os.path.join(os.getcwd(), "build", "ios10")

    if args.run_id:
        download_artifacts(gh, args.run_id, outdir)
        return 0

    # 连通性预检
    try:
        gh.request("GET", "/user")
        print("[*] GitHub API 连通（" + ("代理" if args.proxy else "直连") + "）")
    except Exception as e:
        print(f"[!] GitHub API 不通：{e}")
        print("    网络恢复后重试；若直连不通可加 --proxy http://127.0.0.1:10808")
        return 2

    dispatch(gh)
    if args.no_wait:
        print("[*] --no-wait：已触发，不等待。可在 Actions 页面查看。")
        return 0

    time.sleep(8)
    run = latest_run(gh)
    if not run:
        print("[!] 未找到刚触发的 run")
        return 1
    print(f"[*] 跟踪 run #{run['run_number']} id={run['id']} html={run['html_url']}")
    ok = wait_and_download(gh, run["id"], outdir)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
