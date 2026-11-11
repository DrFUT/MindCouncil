# v0.5.0 正式发布 · 验收记录

发布日期：2026-11-11
版本：`v0.5.0`（versionName `0.5.0` / versionCode `6`）
包名：`com.mindcouncil.mind_council`
性质：**正式公开发布**（非 dry-run、非预发布）

---

## 1. 发布来源

| 项 | 值 |
| --- | --- |
| 源码仓库 | `DrFUT/MindCouncil`（Private） |
| 发行仓库 | `DrFUT/MindCouncil-Releases`（Public） |
| Workflow | `.github/workflows/release.yml` |
| 触发方式 | `workflow_dispatch`，`dry_run=false`、`prerelease=false` |
| Run ID | `42961251759` |
| Run URL | https://github.com/DrFUT/MindCouncil/actions/runs/42961251759 |
| 提交 SHA | `d054360615bc08192e8bf09f54d9c47e25b16f91` |
| 开始时间 | 2026-11-11T04:45:06Z |
| 完成时间 | 2026-11-11T04:53:50Z（约 8 分 33 秒） |
| 结论 | `success` |

Release 页面：https://github.com/DrFUT/MindCouncil-Releases/releases/tag/v0.5.0
Tag：`v0.5.0` → 发行仓库自身提交 `a5d9224b`（`release: v0.5.0`），**不打在源码仓库**，避免归档泄露私有源码。
创建时间 `2026-11-11T04:53:44Z`，发布 `2026-11-11T04:53:50Z`，`draft=false`、`prerelease=false`。

---

## 2. 最终资产

| 资产 | 大小 | SHA-256 |
| --- | --- | --- |
| `MindCouncil-v0.5.0.apk` | 55,414,984 B | `a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767` |
| `release-notes.md` | 4,029 B | `df8868931b7a8eb2e2e31152da0df06d42cf72a53650fa360f9c683c1e551f3c` |
| `SHA256SUMS.txt` | 89 B | `4a12bda09e1ad3997d8d9c0b3e0032959e36e31e6c523ea0a63ee2b911b93d48` |
| `update-manifest.json` | 4,876 B | `9cb2c22e6ce8ca546aecbd87e42471cd9fcc46ffa42591e6ec24be95f18c7198` |

APK 下载链接：
https://github.com/DrFUT/MindCouncil-Releases/releases/download/v0.5.0/MindCouncil-v0.5.0.apk

---

## 3. 验收结果（逐项）

| # | 检查项 | 结果 | 依据 |
| --- | --- | --- | --- |
| 1 | Actions 全部必要步骤成功 | **PASS** | 18 步：16 `Publish to releases repository` = success，17 `Verify published asset digest` = success；仅 6 `Guard`（dry-run 专用）与 15 `Upload dry-run artifacts`（dry-run 专用）按设计 skipped |
| 2 | 发行仓库存在 v0.5.0 Release | **PASS** | `gh release view v0.5.0` 返回，`draft=false`、`prerelease=false` |
| 3 | Tag 存在 | **PASS** | `refs/tags/v0.5.0` → 提交 `a5d9224b` |
| 4 | APK 可从公开链接下载 | **PASS** | 未带任何认证，`curl` 从 releases/download 拉到完整 55,414,984 字节（曾中断一次，断点续传补齐，最终字节数精确一致） |
| 5 | 包名 / 版本号 / versionCode | **PASS** | `aapt2 dump badging`：`com.mindcouncil.mind_council`、`0.5.0`、`6`、minSdk 24、targetSdk 36、label 主脑议会 |
| 6 | APK 签名验证通过 | **PASS** | `apksigner verify` 退出码 0，`Verified using v2 scheme: true`，1 个签名者 |
| 7 | 签名证书 SHA-256 与预期一致 | **PASS** | `fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f`，DN `CN=Mind Council Release, OU=Android, O=DrFUT, C=CN` |
| 8 | SHA256SUMS 与实际 APK 一致 | **PASS** | `sha256sum -c SHA256SUMS.txt` → `MindCouncil-v0.5.0.apk: OK` |
| 9 | Manifest 内容正确、下载链接可访问 | **PASS** | 18 个字段全部核对：`sha256`/`apkSize`/`signingCertificateSha256`/`packageName`/`versionName`/`versionCode`/`minSdkVersion`/`tagName`/`apkDownloadUrl`/`draft`/`prerelease` 与实测一致；清单内的下载链接即第 4 项实测可用的链接 |
| 10 | workflow 摘要 SHA-256 与发行资产一致 | **PASS** | 日志第 1116–1118 行：`manifest sha256 = a787287e…5767` / `release asset digest = sha256:a787287e…5767` / `清单与发行资产 digest 一致。`；本地实测下载文件同为 `a787287e…5767` |
| 11 | 源码仓库仍为 Private | **PASS** | `gh api repos/DrFUT/MindCouncil` → `private=true, visibility=private` |
| 12 | 未发布源码 / keystore / key.properties / Token / 凭据 | **PASS** | 发行仓库 `main` 完整文件树仅 6 个文件：`.gitignore`、`README.md`、`SHA256SUMS.txt`、`release-notes-template.md`、`update-manifest.example.json`、`update-manifest.json`；按 `\.(jks\|keystore\|p12\|properties)$\|token\|secret\|password` 扫描结果为空；源码仓库 Tag 列表为空 |

第 10 项的完整证据行（`workflow-log-run-42961251759.txt` 1116–1118 行）：

```
manifest sha256       = a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767
release asset digest  = sha256:a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767
清单与发行资产 digest 一致。
```

---

## 4. 一条 NOT VERIFIED

| 项 | 状态 | 说明 |
| --- | --- | --- |
| `https://raw.githubusercontent.com/.../update-manifest.json` 在本机可读取 | **NOT VERIFIED** | 本机对该域名的网络不可达：走代理报 `schannel: server closed abruptly`，直连 20 秒超时；同一时刻 `api.github.com` 返回 200。**清单文件本身已确认在 `main` 上且与 Release 资产哈希完全相同**（`9cb2c22e…`，经 API 读取比对），只是本机取不到这个 URL。App 的更新检查走的就是这个域名，如果你的网络同样取不到，应用内「检查更新」会失败——这是更新通道的设计特性，不是本次发布引入的问题 |

---

## 5. 关于 SHA-256 与历史 dry-run 不一致

最终发布的 APK SHA-256 是 `a787287e…5767`，**不等于**早期 dry-run 的 `060f9fe0…ee6d`，也不等于任何历史构建值。这是已知且已验证的现象，不是异常：

同一提交（`d054360`）在 CI 内构建三次，得到三个不同哈希，字节数都是 55,414,984：

| 运行 | 提交 | SHA-256 |
| --- | --- | --- |
| 42802593107（dry-run） | `c48aef2` | `060f9fe01ce120d6f4449d913299a579805628d149b47884a962fcc908ffee6d` |
| 42810694939（dry-run 预检） | `d054360` | `9091512ffc1ccf6065290e7b7d3ccfb50fa14e792eb6fc534bb77eebf36ab574` |
| 42961251759（正式发布） | `d054360` | `a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767` |

取证方法与结论（对前两个包逐字节比对）：

- 431 个 zip 条目名称、顺序、CRC32 全部相同；
- `unzip -p` 串联全部条目解压内容后 SHA-256 完全相同（`6f7b10ca…9192`）；
- 字节差异共 5,523 处，区间 `55,378,381–55,383,923`，**完全落在 8,184 字节的 APK 签名块内**（签名块 magic 位置两侧同为 `55,384,452`，尺寸字段两侧同为 `0x1ff8`）；
- 结论：**载荷逐字节相同，只有签名块字节不同**。Android/Flutter 构建在签名层面不可复现。

因此「发布的包与某次 dry-run 的包字节完全相同」这个目标在现有工具链下无法达成。本次发布以最终资产的实际哈希为准，清单、校验和、GitHub 资产 digest 三者一致，链条自洽。

---

## 6. 发行说明中的迁移风险（已如实标注，未标 PASS）

`release-notes.md`（= `docs/release-notes/v0.5.0.md`，1,999 字符）已明确写入：

1. v0.5.0 是首次采用独立正式 Android Release 签名证书的版本；
2. 从 v0.4.0 旧 Debug 签名迁移不能直接覆盖安装（`INSTALL_FAILED_UPDATE_INCOMPATIBLE`）；
3. 必须先导出 `.mcbak` → 卸载旧版 → 安装 v0.5.0 → 导入备份（四步，顺序不可颠倒）；
4. **真实 Android 设备上的卸载、安装、导入、冷启动、异常回滚尚未完成验收**；
5. 用户已明确知晓并接受该风险，本版据此授权发布。

真机迁移验收的状态在 `../v0.5.0-migration-20261110/MIGRATION_ACCEPTANCE_REPORT.md` 中被标为 `BLOCKED`，**从未标为 PASS**，本文件不改变该结论。

---

## 7. 本次发布前的失败尝试（保留记录）

在此之前有过一次发布失败：run `42829087482`（2026-11-10T13:56:03Z）。

- 失败步骤：16 `Publish to releases repository`，`exit code 128`；
- 报错：`fatal: unable to access 'https://x-access-token:***@github.com/DrFUT/MindCouncil-Releases.git/': URL rejected: Malformed input to a URL function`；
- 根因：`RELEASES_REPO_TOKEN` 含 URL 非法字符（粘贴带入的空白/换行），不是权限或仓库配置问题；
- 影响：**零写入**——发行仓库当时 Release 0 / Tag 0 / `main` 仍为 `035e6fb3`，无任何部分资产；
- 修复：用户在 `2026-11-11T04:41:27Z` 重设该 Secret，本次重试通过。

---

## 8. 本目录内容

| 文件 | 说明 |
| --- | --- |
| `RELEASE_VERIFICATION.md` | 本文件 |
| `workflow-log-run-42961251759.txt` | 发布运行完整日志（含 ANSI 颜色码，未清洗） |
| `SHA256SUMS.published.txt` | 发行资产原文 |
| `update-manifest.published.json` | 发行资产原文 |
| `release-notes.published.md` | 发行资产原文 |

APK 本身不入库（`.gitignore` 忽略 `*.apk`）：55 MB 二进制没有必要进 Git，字节数与 SHA-256 已完整固定其身份，任何人从公开链接下载都能复现校验。
