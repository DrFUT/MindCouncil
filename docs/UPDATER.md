# 应用内更新器 · 架构与安全模型（v0.3.0 起，v0.5.1 网络通道改造；首个发行版本 v0.5.1 / `0.5.1+7`）

> 目标：让「主脑议会」能长期发版、老用户能安全升级，同时不给源码、密钥和用户数据开口子。
>
> **v0.5.1 变更**：把清单获取从「只请求 `raw.githubusercontent.com`」改成
> **API-first**（GitHub REST API + 公开 Release 资产），Raw 降为备用通道。
> 原因见 §1.1。安全链与安装约束未放宽，反而新增了 Release 元数据交叉校验。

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

## 1.1 网络通道（v0.5.1：API-first）

**故障背景**：v0.5.0 已正式发布，但用户手机在**不开代理**的情况下能打开 GitHub 网页与
`https://api.github.com/repos/DrFUT/MindCouncil-Releases/releases/latest`，
却打不开 `https://raw.githubusercontent.com/DrFUT/MindCouncil-Releases/main/update-manifest.json`。
旧实现把 Raw 当作唯一清单地址，于是「检查更新」必然失败。本机两次探测（2026-11-11，网络状态不同，结论甚至相反）：

| 端点 | 首次探测 | 同日复测 |
|---|---|---|
| `api.github.com/.../releases/latest` | HTTP 200 | HTTP 403（匿名配额用尽） |
| `api.github.com/.../contents/update-manifest.json?ref=main` | HTTP 200，内容与 Release 资产 SHA-256 一致 | HTTP 403（同上） |
| `github.com/.../releases/download/v0.5.0/update-manifest.json` | 连接失败 | HTTP 302 → 官方资产 CDN |
| `raw.githubusercontent.com/.../update-manifest.json` | 连接失败 | HTTP 200 |

复测的 403 响应体为 `API rate limit exceeded for 54.169.145.88`，`/rate_limit` 显示 `core: 60/60 used`。
这是共享出口 IP 的匿名配额耗尽，**不是 App 缺陷**；`UpdateService` 把 403 与 429 一并映射为「限流」，
主通道失败时才回退 Raw，双通道都失败则明确报连接失败。两次探测结论相反，恰好说明
**任何单一域名都不能作为唯一通道**：用户手机（API 通 / Raw 不通）靠 A1，本机复测（API 限流 / Raw 通）靠 B。

**裸连复测（完全不带代理，最接近用户手机）**：

| 端点 | 裸连结果 |
|---|---|
| `api.github.com/.../releases/latest` | HTTP 200，11624 字节真实 Release JSON |
| `api.github.com/.../contents/update-manifest.json?ref=main` | HTTP 200 |
| `github.com/.../releases/download/v0.5.0/update-manifest.json` | 连接失败（HTTP 000） |
| `raw.githubusercontent.com/.../update-manifest.json` | HTTP 200 |

关键结论：A2 的资产直链在裸连下也会失败，而 A1、A3 都在 `api.github.com` 上可达 ——
**A3（contents 兜底）是必需通道，不是锦上添花**。用这份真实 Release JSON 原文（4 个资产，
`update-manifest.json` digest `9cb2c22e…`、APK digest `a787287e…`，均与清单一致）
跑 `UpdateService.checkForUpdate`，结果为 `updateAvailable / releaseAsset / v0.5.0 /
failure=null / diagnostics=[]`。

**新架构**（地址全部来自 `lib/core/update_config.dart`，App 不接受清单里的任意 URL）：

```
A1  GET https://api.github.com/repos/DrFUT/MindCouncil-Releases/releases/latest
      ├─ User-Agent / Accept: application/vnd.github+json / X-GitHub-Api-Version
      ├─ ETag → If-None-Match → 304 复用已校验快照
      └─ 强校验：url / html_url 归属本发行仓库、tag_name 格式、
         draft=false、稳定通道 prerelease=false、assets 中
         update-manifest.json 唯一且 browser_download_url 属于本仓库该 Tag
A2  GET assets[].browser_download_url
      └─ 手动跟随 302，每一跳重新校验 HTTPS + 主机白名单
         （真实 CDN 主机：release-assets.githubusercontent.com）
A3  A2 传输失败才用：GET api.github.com/.../contents/update-manifest.json?ref=main
      └─ 纯 API 主机、base64 内容，不经过 raw / CDN 域名
B   仅当 A1 失败，或 A2+A3 都失败：GET 原 Raw 清单（备用）

A1 成功 → 清单与 Release 交叉校验：tagName / versionName / 预发布标记 /
         签名钉扎指纹 / apkDownloadUrl / releaseNotesUrl /
         同一 Release 里 APK 资产的 digest 与 size 必须与清单 sha256/apkSize 一致
```

* **Raw 不能覆盖 API 成功**：API 通道拿到清单后不再请求 Raw；Raw 失败也不会改写 API 结果。
* **双失败显示连接失败**：只有 API 与 Raw 都明确返回 404 才按「暂无可用稳定版」处理；
  其它失败一律 `networkError`，**绝不把网络失败误报成「当前已是最新版本」**。
* **失败可区分**：`UpdateFailureCode` 拆出 GitHub API 失败 / 限流 / Release 元数据异常 /
  清单下载失败 / 清单摘要不符 / 清单格式错误 / APK 下载失败 / SHA-256 不符 / 签名不符；
  UI 用不同标题展示，并附逐通道诊断信息（不含任何凭据）。
* **安全违规不换通道**：URL 越界、重定向到第三方、清单摘要对不上、格式错误一律硬拒绝，
  不允许「换一条通道再试」把攻击迹象冲掉。
* 连接超时由 `HttpClient.connectionTimeout`（12s）落实，读取/整体超时由请求上的
  `.timeout()`（20s）落实；App 不带任何 Token / PAT，全部匿名只读。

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
* v0.5.1 新增 `mind_council.update.release_cache.v1`：保存 `ETag`、上次校验通过的 Release 元数据原文与清单原文。
  只有 `If-None-Match` 命中 304 才复用；缓存损坏就清掉并强制无条件重取，绝不拿坏缓存当成功。
  缓存里只有公开发行元数据，没有凭据、没有用户数据。

这些键都在独立的偏好里，**不进入** `mind_council.state.v1` 那份会议记录 JSON。

## 6. 凭据与仓库边界

* App 内**没有任何 GitHub Token**（写权限或读权限都没有），更新全流程匿名只读；
  Token 只存在于 GitHub Actions Secrets，且只授予发行仓库 `Contents: Read and write`。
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
| `test/update_service_test.dart` | 32 项：有更新 / 已最新 / 本机更新 / 设备不兼容 / 5xx / 连接异常 / 超时 / Draft / Pre-release / JSON 损坏 / 下载成功 / 体积不符 / 截断 / SHA 不符 / 取消 / 包名不符 / versionCode 不符 / 签名与清单不符 / 签名与本机不符 / 降级 / 非白名单地址 / 清单 404 / APK 404 / APK 损坏 / 安装事件映射等 |
| `test/update_ui_test.dart` | 18 项：原 16 项 + API/Raw 双失败逐通道诊断 + SHA-256 / 签名失败标题区分 |
| `test/update_api_first_test.dart` | 37 项（v0.5.1）：API-first 请求顺序与请求头、固定发行仓库、Draft/Pre-release/Tag/URL 拒绝、官方 CDN 302、第三方 302 拒绝、重定向上限、清单与 APK 资产 digest 交叉校验、签名钉扎、Raw 备用触发条件、双失败不误报已最新、429 / 403 限流（含 403 时 Raw 可达与不可达两种）、ETag/304、预发布 `/releases` 列表、APK 下载失败与第三方重定向、**真实线上 v0.5.0 清单原文兼容性**、**v0.5.1 清单的旧 Raw 通道兼容性与地址白名单未削弱** |

最后一项直接读取 `docs/migration/evidence/v0.5.0-release-20261111/update-manifest.published.json`
的 4876 字节原文（与线上 Raw / Release 资产逐字节一致），配真实结构的 Release JSON 跑完整条
API-first 链路，防止新增的元数据交叉校验把真实发行数据误判成「不一致」。

本轮验收：`flutter analyze` → `No issues found!`；`flutter test --reporter compact` → **254 项全绿**（v0.5.1 / `0.5.1+7` 发布前基线）。

测试用 `FakeApkBridge` + `MockClient` + 真实临时目录，**不需要真机**；UI 测试的下载器是替身（`testWidgets` 的 FakeAsync 推不动真实文件 I/O），真实下载与五层校验由 service 层用真实临时目录覆盖。

**未执行（两项，均不是 PASS）**：① 真实 Android 设备上的应用内「检查更新 → 下载 → PackageInstaller 确认 → 覆盖升级 v0.5.0 → v0.5.1」；② 旧 Debug 签名版本的卸载 / 安装 / 导入 / 冷启动 / 异常回滚迁移。本机没有可用的 Android 设备 / 模拟器，自动化与接口级验证不等于真机通过。v0.5.1 的应用内升级由用户用手机上的 v0.5.0 亲自验证。
