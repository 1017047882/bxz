# 1:1 验收矩阵

## GitHub Actions 构建实测（2026-12-10）
- 仓库 `1017047882/bxz`（空仓库 → 已推送 main，默认分支 main）。
- workflow `.github/workflows/ios10-build.yml` 已在 main 注册，`workflow_dispatch` 手动触发。
- run #1（48448537411）failure：ObjC 编译错误（`succeeded` 属性缺失、`stack` 未声明标识符、`/*` 嵌套注释）；已修复提交 3a1a875。
- run #2（48448859482）**success**：宿主冒烟 PASS + IPA 打包成功；artifact `bxz-ios10-ipa-2` 已下载。
- run #3（4845xxxxx）**success**：闪退修复版——移除 libarchive，改自包含 ZIP 解析 + `libz` raw inflate；依赖确认无 libarchive、有 libz。
- run #4（48464069533）**success**：UI 改进版（commit `15c5316`）——卸载进度、过滤系统应用、IPA 删除；artifact `bxz-ios10-ipa-4` 已下载，二进制含全部 UI 字符串（UTF-16LE 校验）。
- 产物 `build/ios10/BxzIpaManager-ios10-unsigned.ipa`（UI 改进版 54589 bytes）。构建报告确认 `LC_VERSION_MIN_IPHONEOS version 10.3`、动态依赖全为系统库（UIKit/Foundation/libz/libobjc/libSystem/CoreFoundation）。
- 触发/下载脚本 `Scripts/dispatch-build.py`（直连优先、排队超时自动重 dispatch、手动剥离跨 host Authorization 修复 401）。
- 一键收尾脚本 `Scripts/finish-ui-install.py` + `Scripts/install-ready-ipa.py`（查 run → 下载 → 装 iPad → uiopen → 查崩溃日志；iPad IP 由 `.100` 更正为 `.102`）。

## 真机安装记录（2026-12-10 11:42）
- iPad mini 2（iPad4,4 / Darwin 16.7.0 / iOS 10.3.3），SSH `root@192.168.0.102`（OpenSSH_6.7）。
- UI 改进版安装链全部返回 0：`rm -rf` → SFTP 上传 → `chown -R root:wheel` → `chmod -R 755` → `chmod 4755`（setuid 生效 `-rwsr-xr-x`）→ `ldid -S` → `uicache -a` → respring。
- `uiopen` 启动后 CrashReporter 无 bxz 崩溃日志；拉取设备二进制校验含全部 UI 改进字符串，确认为新版。

## 真机故障诊断与恢复（2026-12-10 11:52–12:05）
- 现象：点击图标无响应/闪退（BackBoard 错误 1100「实例已在运行」）。
- 诊断链条：
  1. 命令行 `exec` 启动 SIGABRT（exit=134）是**假象**——CLI 启动不经 backboardd 正常 launch 流程，GS bootstrap 上下文不完整直接 abort，崩溃日志 `BxzIpaManager-*.ips`（`abort() called` in GraphicsServices）即来自该测试，非真崩溃。
  2. A/B 实验：装回 run#3 旧版同样"崩溃"→ 排除代码问题。
  3. 真相：run#3 实例自昨天 18:45 起驻留内存（进程 3120），重装 run#4 时未先杀进程就 `rm -rf` 换 bundle → 点击激活僵尸实例 → backboardd applicationState 留下脏状态 → 后续点击全部 1100 失败。
  4. setuid root + ldid 伪签名（无 entitlements）下，GS 注册 `<bundle-id>.gsEvents` Mach 服务时 backboardd 校验（bundle 注册/euid/entitlements）不通过不回 ACK，`mach_msg` 同步等待导致首次启动挂死。
- 恢复：`killall -9 BxzIpaManager` 清除僵尸实例 → `uicache -a` 重注册 → 干净启动正常。
- 防范：`finish-ui-install.py` 安装链在 `rm -rf` 前增加 `killall -9 BxzIpaManager`，杜绝"重装换 bundle 但旧实例驻留"的僵尸状态。

## 真机用户验证结论（2026-12-10 12:09）
- ✅ 三项 UI 改动全部符合预期：①卸载进度逐条显示 ②已安装列表不再显示系统应用 ③IPA 删除功能可用。

| # | 需求点 | 实现位置 | 验收动作 | 状态 |
| --- | --- | --- | --- | --- |
| 1 | 参照 tvbox-silicon 的 iOS 10 配置 | `Scripts/package-ios10.sh` / `.github/workflows/ios10-build.yml` / `App/ObjC/Info.plist` | clang `-miphoneos-version-min=10.3`、手工 .app/IPA 组装、minOS 记录与依赖全系统库 | ✅ GitHub Actions run #2 构建通过 |
| 2 | 生成 ios10 应用 | `App/ObjC/`（Objective-C，纯 UIKit/Foundation） | 产物 `BxzIpaManager-ios10-unsigned.ipa`，最低系统 10.3 | ✅ 已产出并下载 IPA |
| 3 | iPad 本机运行（root） | `App/ObjC/main.m` | `setuid(0)` 提权；非 root 弹窗警示并拒绝安装/卸载 | ✅ 真机 root 权限生效（setuid 位 + 提权成功） |
| 4 | 自动扫描 IPA 安装包 | `BXZIpaListViewController.m` + `BXZPaths.m` | 启动/进 Tab/定时（6s）扫描 `/var/mobile/Documents`，列出名称、bundle id、版本、大小、状态 | ✅ 真机验证通过 |
| 5 | 安装操作 | `BXZInstaller.m` + `BXZPlistPatcher.m` + `BXZArchive.m` | 选 IPA → 解压 → 补平台键 → 拷入 `/Applications` → chown/chmod → ldid -S → uicache -a → respring | ✅ 真机验证通过 |
| 6 | 卸载操作 | `BXZUninstaller.m` + `BXZInstalledViewController.m` | 「已安装」Tab 列出应用 → 红色确认 → 移入暂存/删除 → uicache → 可选删数据容器 | ✅ 真机验证通过 |
| 7 | 系统应用保护（UI 改进：不显示系统应用） | `BXZUninstaller.m` / `BXZInstalledViewController.m` | 已安装列表 `if (app.systemApp) continue;` 过滤，去掉 🔒 标记；底层仍拒绝卸载系统应用 | ✅ 真机用户验证通过（12:09） |
| 8 | 数据安全 | `BXZSettings.m` / `BXZUninstaller.m` | 数据容器默认不删（`@NO`）；删除需二次确认且按 bundle id 精确匹配 | 已实现 |
| 9 | PC 侧自安装 | `Scripts/install-on-device.py` | 解包 → 补 plist → SFTP → chown root:wheel + chmod 4755 → ldid -S → uicache -a → respring | ✅ run #4 安装链全返回 0，真机装载成功 |
| 10 | 卸载进度（UI 改进） | `BXZUninstaller.m` / `BXZInstalledViewController.m` | 卸载 Alert 显示「正在移除应用包/处理数据容器/刷新图标缓存/卸载完成」，respring 延后到确认后 | ✅ 真机用户验证通过（12:09） |
| 11 | IPA 包删除（UI 改进） | `BXZIpaListViewController.m` | action sheet 增加红色「删除 IPA 文件」，二次确认后 `removeItemAtPath` 并重新扫描 | ✅ 真机用户验证通过（12:09） |
| 12 | 测试 | `Tests/test_bxz_static.py` / `Tests/BxzCoreSmoke/main.m` | 静态契约测试 16 项 + 宿主逻辑冒烟（路径/设置/plist 补全） | ✅ 静态 16/16 通过；宿主冒烟 CI run #2/#3/#4 PASS |

## 待真机验证清单（iPad mini 2 / iOS 10.3.3）
- [x] 用 `install-on-device.py` 装 bxz，确认桌面图标出现、root 权限显示 ✓。
- [x] 传一个 IPA 到 `/var/mobile/Documents`，确认自动扫描出现「待安装」。
- [x] 点安装，确认应用出现在桌面且可启动（ldid 伪签名 + AppSync 兜底）。
- [x] 到「已安装」Tab 卸载，确认图标消失、数据保留（默认）。
- [ ] 打开「卸载时删除数据容器」再装再卸，确认数据容器被清理。
- [x] 尝试卸载 `com.apple.*` 应用，确认被拒绝（列表已隐藏系统应用；底层保护逻辑保留）。
