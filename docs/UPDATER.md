# 应用内更新器 · 架构与安全模型（v0.3.0）

> 目标：让「主脑议会」能长期发版、老用户能安全升级，同时不给源码、密钥和用户数据开口子。

## 1. 入口与用户可见流程

```
档案 → 关于主脑议会 → 软件更新
```

1. 显示当前版本、`versionCode`、包名、本机签名证书指纹短码、上次检查时间。
2. 「检查更新」只查 **公开发行仓库的正式稳定版清单**（不查私有源码仓库，不查草稿，不查预发布）。
3. 有新版 → 展示版本号、体积、发布时间、发行说明、清单 SHA-256 前缀 → 用户点「下载并安装」。
4. 下载中显示百分比与体积，可随时取消。
5. 下载完成 → 五层校验（见 §3）→ 交给 **系统安装程序**（PackageInstaller 会话 + 系统确认界面）。
6. 安装成功 / 取消 / 冲突 / 失败都会回到明确状态，**当前版本与本地会议记录不受影响**。

启动时检查是可选的（默认开），受 **12 小时频率限制**，且只查清单、不下载。启动检查在 `main.dart` 注入 `UpdateService` 后于首帧执行，发现新版本只用一条可关闭的 SnackBar 提示（8 秒，带「查看」），**不会自动下载**；`MindCouncilApp(updateService: null)` 表示完全不检查（测试默认走这条）。

## 2. 清单协议 `update-manifest.json`

| 字段 | 类型 | 校验规则 |
|---|---|---|
| `schemaVersion` | int | 必须等于 `1` |
| `appName` | string | 非空 |
| `packageName` | string | 必须等于 `com.mindcouncil.mind_council` |
| `versionName` | string | `x.y.z` |
| `versionCode` | int | 正整数 |
| `tagName` | string | `vX.Y.Z`，且必须等于 `v{versionName}` |
| `releaseName` | string | 非空 |
| `publishedAt` | string | 可解析的 ISO 8601 |
| `apkAssetName` | string | `MindCouncil-vX.Y.Z.apk`，且必须等于 `MindCouncil-v{versionName}.apk` |
| `apkDownloadUrl` | string | HTTPS；主机在白名单；前缀必须是本发行仓库的 `/releases/download/`；文件名必须等于 `apkAssetName` |
| `apkSize` | int | `0 < size ≤ 300 MB` |
| `sha256` | string | 64 位十六进制（归一化后小写） |
| `signingCertificateSha256` | string | 64 位十六进制 |
| `minSdkVersion` | int | 正整数，且 ≤ 设备 SDK |
| `releaseNotesUrl` | string | 必须以本发行仓库的 `/releases/tag/` 开头 |
| `releaseNotes` | string | 非空 |
| `draft` | bool | 为 `true` 一律拒绝 |
| `prerelease` | bool | 稳定通道为 `true` 一律拒绝；预发布通道才允许 |

任一条不满足 → **整份清单作废**，错误逐条报出（不是只报第一条）。稳定通道与预发布通道是两个文件：`update-manifest.json` 与 `update-manifest-prerelease.json`，预发布永远不写稳定通道。

## 3. 五层校验链（顺序不可调换）

| 层 | 检查 | 失败后的处理 |
|---|---|---|
| 1 | 清单字段合法性（§2） | 不下载，报具体字段 |
| 2 | `content-length` 与清单 `apkSize` 一致 | 立即中断，不浪费带宽 |
| 3 | 流式 SHA-256 与清单 `sha256` 一致 | 删文件，拒绝 |
| 4 | 系统解析 APK：包名 与 清单一致、APK 内 `versionCode` 与清单一致 | 删文件，拒绝 |
| 5 | APK 签名证书 SHA-256 == 清单声明 == **本机已安装 App 的证书**（若配置了固定指纹，还要 == 固定值） | 删文件，拒绝 |

要点：

* SHA-256 只证明「文件与清单一致」，**不构成发布者身份认证**；身份只由第 5 层的证书指纹确认。
* 第 5 层与「本机已安装证书」比较，是因为 Android 覆盖安装本身就要求同证书；提前拦截比让系统事后报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE` 更清楚。
* 任何一层失败都会删除 `.part` 半成品文件（`update_service_test.dart` 有对应断言）。
* 校验结论全部在 Dart 层计算，原生只提供**原始事实**（包名 / 版本 / 证书摘要），便于审计与测试。

## 4. Android 安装桥（MainActivity.kt）

MethodChannel：`mind_council/updater`

| 方法 | 作用 |
|---|---|
| `getInstalledInfo` | 本机版本、`sdkInt`、签名指纹、是否已允许安装未知应用 |
| `inspectApk(path)` | 用系统解析器读 APK 的包名 / versionCode / 证书指纹；损坏时抛 `invalid_apk` |
| `canRequestPackageInstalls` | API 26+ 才有真实含义，低版本返回 `true` |
| `openUnknownSourcesSettings` | 跳 `ACTION_MANAGE_UNKNOWN_APP_SOURCES`，失败逐级回退到应用详情页 / 应用管理页 |
| `startInstall(path)` | 开 `PackageInstaller` 会话写入 APK 并 `commit()` |
| `getUpdatesDirectory` | 返回 `cacheDir/updates`，顺带清理历史 `.part` |
| 回调 `installEvent` | `started` / `user_action` / `installed` / `aborted` / `blocked` / `incompatible` / `conflict` / `storage` / `failure` |

**为什么选 PackageInstaller 而不是 FileProvider + `ACTION_VIEW`**

* 会话安装不需要把 APK 暴露成 `content://` URI，权限面更小；
* 系统仍然会弹安装确认界面（非特权应用无法绕过），符合「禁止绕过 Android 安装确认」；
* 结果通过 `STATUS_*` 明确分类，比 `ACTION_VIEW` 的「界面关了但不知道结果」更可判断。

**已知限制（如实记录）**：安装结果依赖动态注册的 `BroadcastReceiver`。若安装期间进程被系统回收，`installEvent` 不会回传，页面会停在「等待系统安装」；此时以系统界面结果为准，下次启动读到的 `versionCode` 即真实状态。这是原型层面的取舍，没有引入前台服务/WorkManager。

## 5. 自动检查策略

* 开关：`启动时检查更新`（默认开），写入 `mind_council.update.auto_check.v1`。
* 频率：`UpdatePreferences.isAutoCheckDue()` 要求距上次检查 ≥ 12 小时。
* 静默检查失败（网络不可用）**不弹红字**，退回可手动检查状态，不影响 App 使用。
* 缓存：最近一次清单写入 `mind_council.update.last_manifest.v1`，读取时同样过一遍 §2 校验（缓存被篡改也不可信）。

这些键都在独立的偏好里，**不进入** `mind_council.state.v1` 那份会议记录 JSON。

## 6. 凭据与仓库边界

* App 内**没有任何 GitHub 写权限 Token**，更新全流程只读。
* `RELEASES_REPO_TOKEN` 只存在于 GitHub Actions Secrets，且只授予发行仓库 `Contents: Read and write`。
* 签名 keystore 只在 CI 里临时解码、构建后 `rm`；仓库里只有 `*.jks` 的忽略规则，没有密钥本体。
* 发行仓库只放 `MindCouncil-vX.Y.Z.apk`、`SHA256SUMS.txt`、`update-manifest.json`、`release-notes.md`，不含源码、不含用户数据。

## 7. 本地校验清单（发布后自查）

```bash
dart run tool/validate_manifest.dart ../MindCouncil-Releases/update-manifest.json
```

用 App 自己的解析器把清单过一遍，退出码 0 才算通过；不通过会逐条打印问题码。
CI 的 dry-run 产物也可以这样验：`gh run download <run-id> -n mindcouncil-dry-run-v<ver> -D /tmp/dry` 之后指向 `update-manifest.json`。

## 8. 测试覆盖（`flutter test`）

| 文件 | 覆盖 |
|---|---|
| `test/update_manifest_test.dart` | 23 项：16 字段全绿用例 + 每个字段的非法用例 + 多错误并报 + 指纹归一化 + 往返序列化 |
| `test/update_service_test.dart` | 25 项：有更新 / 已最新 / 本机更新 / 设备不兼容 / 5xx / 连接异常 / 超时 / Draft / Pre-release / JSON 损坏 / 下载成功 / 体积不符 / 截断 / SHA 不符 / 取消 / 包名不符 / versionCode 不符 / 签名与清单不符 / 签名与本机不符 / 降级 / 非白名单地址 / 清单 404 / APK 404 / APK 损坏 / 安装事件映射 |
| `test/update_ui_test.dart` | 16 项：当前版本展示 / 新版本卡 / 已最新 / 网络错误重试 / 安装权限引导 / 下载→校验→调用安装 / 取消下载 / 校验失败不调用安装 / 安装成功 / 取消安装 / 签名冲突 / 关于页入口 / 启动检查提示 / 已最新不打扰 / 关闭开关不发请求 / 12 小时内不重复请求 |

测试用 `FakeApkBridge` + `MockClient` + 真实临时目录，**不需要真机**；UI 测试的下载器是替身（`testWidgets` 的 FakeAsync 推不动真实文件 I/O），真实下载与五层校验由 service 层用真实临时目录覆盖。

**未执行**：真机/模拟器上的实际安装与覆盖升级（本机没有可用的 Android 设备/模拟器），详见交付报告中的「未完成事项」。
