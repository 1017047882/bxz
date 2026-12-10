# bxz IPA 管理器 — 设计说明

## 定位
在越狱 iPad mini 2（iOS 10.3.3）本机运行的 IPA 管理器：扫描 Documents 目录中的 IPA，
完成安装与卸载，构建与配置参照 tvbox-silicon 的 iOS 10 路线。

## 架构分层

| 层 | 文件 | 职责 |
| --- | --- | --- |
| UI | `BXZIpaListViewController` / `BXZInstalledViewController` / `BXZSettingsViewController` | IPA 列表（自动扫描）、已安装/卸载、设置 |
| 业务 | `BXZInstaller` / `BXZUninstaller` / `BXZManifest` | 安装链、卸载链、清单 |
| 解析 | `BXZArchive` / `BXZPlistPatcher` / `BXZIpaItem` | libarchive 读 IPA、补全平台键、模型 |
| 系统 | `BXZProcess` / `BXZPaths` / `BXZSettings` | root shell 执行、路径、设置持久化 |

## 自动扫描
- 目录：`/var/mobile/Documents`（可在设置里加入 `/var/root/Documents`），递归深度 2。
- 触发：App 启动、进入 IPA Tab、以及 NSTimer 周期（默认 6 秒，可关）。
- 解析：libarchive 直接读 `Payload/*.app/Info.plist`，不落地解压，速度快；无法解析的 IPA 标记「解析失败」并给出原因。
- 去重/状态：与 `installed.plist` 清单按 bundle id 比对，显示「待安装 / 已安装」。

## 安装链（对齐 mini 已验证的免签通道）
1. `BXZArchive extractIPA` 解压 IPA 到独立暂存目录（绕开设备损坏的 unzip）。
2. `BXZPlistPatcher` 补全 `CFBundleSupportedPlatforms` / `DTPlatformName` /
   `UIDeviceFamily` / `CFBundleInfoDictionaryVersion` 等键——缺键会被 lsd 拒绝。
3. 拷贝 `.app` 到 `/Applications/<Name>.app`；同名旧包先 `mv` 到 `.bak-<时间戳>`（可回滚）。
4. `chown -R root:wheel` + `chmod -R 755`。
5. `ldid -S` 对主二进制及内嵌 dylib/appex 伪签名（AppSync 已装可兜底）。
6. `uicache -a` 注册图标。
7. 写 `installed.plist` 清单。
8. `killall SpringBoard` respring（设置可关）。

## 卸载链
1. 枚举 `/Applications` 与 `/var/containers/Bundle/Application` 下的 `.app`，读 Info.plist。
2. `com.apple.*` 与 `/System/` 应用标记 🔒，禁止卸载。
3. UI 用红色破坏性按钮确认；`mv` 应用包到暂存区（可回滚）再 `rm -rf` 兜底。
4. 数据容器**默认不删**；仅当设置开启「卸载时删除数据容器」时，
   按 `.com.apple.mobile_container_manager.metadata.plist` 的 `MCMMetadataIdentifier` 精确匹配后删除。
5. `uicache -a`；可选 respring；移除清单记录。

## 权限模型
- App 主二进制由 PC 侧脚本 `chmod 4755` 设为 setuid root；启动时 `setuid(0)` 提权。
- 非 root 时 UI 顶部警示，安装/卸载接口直接拒绝（code 401）。

## 构建与交付
- `Scripts/package-ios10.sh`：命令行 clang、minOS 10.3、链接 libarchive、手工组装 IPA。
- `.github/workflows/ios10-build.yml`：macOS runner 上构建并上传 IPA + 报告。
- `Scripts/install-on-device.py`：PC → iPad 免签安装本 App（paramiko SFTP）。
