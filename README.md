# bxz — iPad IPA 管理器（iOS 10）

在越狱 **iPad mini 2 / iOS 10.3.3** 本机运行的 IPA 管理器：自动扫描 `/var/mobile/Documents`
中的 IPA，完成**安装**与**卸载**。构建配置参照 `tvbox-silicon` 的 iOS 10 命令行路线。

## 功能
- **自动扫描 IPA**：启动 / 进入 Tab / 定时扫描 Documents 目录，解析 bundle id、版本、大小、状态。
- **安装**：IPA 解包 → 补全 Info.plist 平台键 → 拷入 `/Applications` → `chown` + `ldid -S` 伪签名 → `uicache -a` → respring。
- **卸载**：列出已安装应用 → 红色确认 → 移入暂存/删除 → `uicache -a`；系统应用禁止卸载，数据容器默认保留。
- **root 权限守卫**：主二进制 setuid root，非 root 时拒绝安装/卸载。

## 目录
| 路径 | 说明 |
| --- | --- |
| `App/ObjC/` | Objective-C 源码（纯 UIKit/Foundation，minOS 10.3） |
| `Scripts/package-ios10.sh` | 命令行 clang + 手工 .app/IPA 组装（macOS runner） |
| `Scripts/install-on-device.py` | PC → iPad 免签安装本 App（paramiko SFTP） |
| `Scripts/test-core.sh` | 宿主 Foundation 逻辑冒烟 |
| `Tests/test_bxz_static.py` | 静态契约验收测试 |
| `Docs/DESIGN.md` | 架构与安装/卸载链设计 |
| `Docs/ACCEPTANCE.md` | 1:1 验收矩阵 |

## 构建
```bash
bash Scripts/test-core.sh        # 宿主逻辑冒烟（需 macOS clang）
bash Scripts/package-ios10.sh    # 产出 build/ios10/BxzIpaManager-ios10-unsigned.ipa
```
或用 GitHub Actions：手动触发 `bxz iOS 10 IPA build`（macos-15），下载 artifact。

## 安装到 iPad（PC 侧，免签通道）
需要 iPad 已开 SSH（root/alpine）、已装 AppSync / ldid / uicache：
```bash
python Scripts/install-on-device.py build/ios10/BxzIpaManager-ios10-unsigned.ipa --host 192.168.0.101
```
脚本会把主二进制设为 `chmod 4755`（setuid root），确保 App 内 `setuid(0)` 生效。

## 使用
1. 把要装的 IPA 复制到 iPad 的 `/var/mobile/Documents`（可用 mini 的 iPad 文件传输服务）。
2. 打开 bxz →「IPA 包」→ 自动扫描 → 点 IPA →「安装此 IPA」。
3. 「已安装」→ 点应用 →「卸载」（危险操作，红色确认；数据容器默认保留）。
4. 「设置」可关闭自动扫描/respring，或开启「扫描 root 文档」「卸载时删除数据容器」。

## 测试
```bash
python Tests/test_bxz_static.py   # 无需设备，静态契约 14 项
```
