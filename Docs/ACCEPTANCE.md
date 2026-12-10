# 1:1 验收矩阵

## GitHub Actions 构建实测（2026-12-10）
- 仓库 `1017047882/bxz`（空仓库 → 已推送 main，默认分支 main）。
- workflow `.github/workflows/ios10-build.yml` 已在 main 注册，`workflow_dispatch` 手动触发。
- run #1（48448537411）failure：ObjC 编译错误（`succeeded` 属性缺失、`stack` 未声明标识符、`/*` 嵌套注释）；已修复提交 3a1a875。
- run #2（48448859482）**success**：宿主冒烟 PASS + IPA 打包成功；artifact `bxz-ios10-ipa-2` 已下载。
- 产物 `build/ios10/BxzIpaManager-ios10-unsigned.ipa`（50 KB）。构建报告确认 `LC_VERSION_MIN_IPHONEOS version 10.3`、动态依赖全为系统库（UIKit/Foundation/libarchive/libobjc/libSystem/CoreFoundation）。
- 触发/下载脚本 `Scripts/dispatch-build.py`（直连优先、排队超时自动重 dispatch、手动剥离跨 host Authorization 修复 401）。

| # | 需求点 | 实现位置 | 验收动作 | 状态 |
| --- | --- | --- | --- | --- |
| 1 | 参照 tvbox-silicon 的 iOS 10 配置 | `Scripts/package-ios10.sh` / `.github/workflows/ios10-build.yml` / `App/ObjC/Info.plist` | clang `-miphoneos-version-min=10.3`、手工 .app/IPA 组装、minOS 记录与依赖全系统库 | ✅ GitHub Actions run #2 构建通过 |
| 2 | 生成 ios10 应用 | `App/ObjC/`（Objective-C，纯 UIKit/Foundation） | 产物 `BxzIpaManager-ios10-unsigned.ipa`，最低系统 10.3 | ✅ 已产出并下载 IPA |
| 3 | iPad 本机运行（root） | `App/ObjC/main.m` | `setuid(0)` 提权；非 root 弹窗警示并拒绝安装/卸载 | 已实现 |
| 4 | 自动扫描 IPA 安装包 | `BXZIpaListViewController.m` + `BXZPaths.m` | 启动/进 Tab/定时（6s）扫描 `/var/mobile/Documents`，列出名称、bundle id、版本、大小、状态 | 已实现 |
| 5 | 安装操作 | `BXZInstaller.m` + `BXZPlistPatcher.m` + `BXZArchive.m` | 选 IPA → 解压 → 补平台键 → 拷入 `/Applications` → chown/chmod → ldid -S → uicache -a → respring | 已实现，待真机验证 |
| 6 | 卸载操作 | `BXZUninstaller.m` + `BXZInstalledViewController.m` | 「已安装」Tab 列出应用 → 红色确认 → 移入暂存/删除 → uicache → 可选删数据容器 | 已实现，待真机验证 |
| 7 | 系统应用保护 | `BXZUninstaller.m` | `com.apple.*` / `/System/` 标记 🔒，拒绝卸载 | 已实现 |
| 8 | 数据安全 | `BXZSettings.m` / `BXZUninstaller.m` | 数据容器默认不删（`@NO`）；删除需二次确认且按 bundle id 精确匹配 | 已实现 |
| 9 | PC 侧自安装 | `Scripts/install-on-device.py` | 解包 → 补 plist → SFTP → chown root:wheel + chmod 4755 → ldid -S → uicache -a → respring | 已实现，待真机验证 |
| 10 | 测试 | `Tests/test_bxz_static.py` / `Tests/BxzCoreSmoke/main.m` | 静态契约测试 14 项 + 宿主逻辑冒烟（路径/设置/plist 补全） | ✅ 静态 14/14 通过；宿主冒烟 CI run #2 PASS |

## 待真机验证清单（iPad mini 2 / iOS 10.3.3）
- [ ] 用 `install-on-device.py` 装 bxz，确认桌面图标出现、root 权限显示 ✓。
- [ ] 传一个 IPA 到 `/var/mobile/Documents`，确认自动扫描出现「待安装」。
- [ ] 点安装，确认应用出现在桌面且可启动（ldid 伪签名 + AppSync 兜底）。
- [ ] 到「已安装」Tab 卸载，确认图标消失、数据保留（默认）。
- [ ] 打开「卸载时删除数据容器」再装再卸，确认数据容器被清理。
- [ ] 尝试卸载 `com.apple.*` 应用，确认被拒绝。
