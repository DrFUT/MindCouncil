# 发布手册

本文描述主脑议会的正式发行流程。所有操作都在**私有源码仓库** `DrFUT/MindCouncil` 里发起，产物落在**公开发行仓库** `DrFUT/MindCouncil-Releases`。

---

## 1. 仓库分工

| 仓库 | 可见性 | 内容 |
|---|---|---|
| `DrFUT/MindCouncil` | Private | 完整 Flutter 源码、测试、CI、发行工作流、开发文档 |
| `DrFUT/MindCouncil-Releases` | Public | README、发行说明、APK、`SHA256SUMS.txt`、`update-manifest.json` |

发行仓库**不放源码**。发行仓库的 Tag 指向它自己的提交，所以 GitHub 自动生成的 Source code 归档只包含 README 等文件，不会泄露私有源码。

---

## 2. 需要配置的 Secrets

在 `DrFUT/MindCouncil` → Settings → Secrets and variables → Actions 添加：

| 名称 | 类型 | 用途 | 怎么来 |
|---|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | Secret | 正式签名 keystore 的 Base64 | `base64 -w0 release.jks`（Windows 用 `certutil -encodehex -f` 或 Git Bash 的 `base64`） |
| `ANDROID_KEYSTORE_PASSWORD` | Secret | keystore 口令 | 自己设定，至少 16 位 |
| `ANDROID_KEY_ALIAS` | Secret | 密钥别名 | `keytool -list -keystore release.jks` 查看 |
| `ANDROID_KEY_PASSWORD` | Secret | 密钥口令 | 自己设定 |
| `RELEASES_REPO_TOKEN` | Secret | 跨仓库发布 | **Fine-grained PAT**，只授权 `MindCouncil-Releases` 一个仓库的 `Contents: Read and write` |

Repository **variable**（不是 secret）：

| 名称 | 用途 |
|---|---|
| `EXPECTED_CERT_SHA256` | 固定签名证书指纹。配置后，CI 构建出的证书必须与之一致，否则发布失败——防止签名被悄悄换掉 |

> `RELEASES_REPO_TOKEN` **不要**用账户级 classic token，也不要用 `gh` 登录用的 OAuth token。必须是只对发行仓库有写权限的 fine-grained PAT。

---

## 3. 发布流程

### 3.1 准备版本

1. 改 `pubspec.yaml` 的 `version: X.Y.Z+N`（`N` 必须严格递增）。
2. 改 `lib/core/constants.dart` 的 `AppConstants.version`。
3. （可选）写 `docs/release-notes/vX.Y.Z.md`，会被发布工作流直接采用。
4. 本地跑 `flutter analyze` 和 `flutter test`。

### 3.2 先 dry-run

在 GitHub Actions 里手动触发 `Release` 工作流：

- `dry_run`: ✅ 勾选
- `prerelease`: 按需
- `version`: 留空

它会完整跑：分析 → 测试 → 构建 → 包名/版本核验 → 签名核验 → SHA-256 → manifest，然后把 APK 与清单作为 artifact 上传，**不碰发行仓库**。

### 3.3 正式发布

推送标签即可：

```bash
git tag vX.Y.Z
git push origin vX.Y.Z
```

或者手动触发并取消勾选 `dry_run`。

工作流会：

1. 再次跑分析、测试（不通过直接停）。
2. 构建 release APK。
3. 校验包名 `com.mindcouncil.mind_council`、`versionName`、`versionCode`。
4. 校验签名证书；配置了 `EXPECTED_CERT_SHA256` 时必须一致。
5. 计算 SHA-256，生成 `SHA256SUMS.txt` 与 `update-manifest.json`。
6. 检查发行仓库里 Tag / Release 是否已存在，**存在就失败，绝不覆盖**。
7. 提交清单到发行仓库，打轻量 Tag。
8. 创建 Release 并上传 `MindCouncil-vX.Y.Z.apk`、`SHA256SUMS.txt`、`update-manifest.json`、`release-notes.md`。
9. 发布后调用 Release Asset API 取回资产 `digest`，与清单里的 `sha256` 比对，**不一致即失败**（GitHub 未提供 digest 时降级为 warning，清单哈希仍由本工作流自行计算）。
10. 无论成败，收尾都删掉 `android/key.properties`、临时 keystore 目录与工作目录里的 APK。

### 3.4 预发布

勾选 `prerelease` 后，清单写到 `update-manifest-prerelease.json`，**不会**动稳定的 `update-manifest.json`。`--latest` 也不会指向预发布版本。

---

## 4. 更新通道（v0.5.1 起 API-first）

> **版本记录**：API-first 更新器随 **v0.5.1（`0.5.1+7`，versionCode 7）** 首次发行。触发发布时 workflow 的 `version` 输入必须**留空**，由 `pubspec.yaml` 生成 `TAG=v0.5.1`；若传 `v0.5.1`，`TAG="v${VERSION_NAME}"` 会变成 `vv0.5.1`，且 APK 的 versionName 比对直接失败。

App 的主通道是 GitHub 官方只读接口与公开 Release 资产：

```
# 1. 查询最新正式稳定版 Release
https://api.github.com/repos/DrFUT/MindCouncil-Releases/releases/latest

# 2. 从该 Release 的 assets 精确找 update-manifest.json，
#    用 browser_download_url 下载（会 302 到官方资产 CDN）
https://github.com/DrFUT/MindCouncil-Releases/releases/download/vX.Y.Z/update-manifest.json

# 3. 资产直链不通时，同一 API 主机的 contents 端点兜底（base64 内容）
https://api.github.com/repos/DrFUT/MindCouncil-Releases/contents/update-manifest.json?ref=main
```

原 Raw 地址**只在上面这条 API 主通道整体失败时**才作为备用使用：

```
https://raw.githubusercontent.com/DrFUT/MindCouncil-Releases/main/update-manifest.json
```

- **为什么改**：`raw.githubusercontent.com` 在部分移动网络（含用户手机裸连 GitHub）不可达，而 `api.github.com` 与 GitHub 网页正常；旧实现只请求 Raw，导致 App 内检查更新必然失败。
- 发行流程**必须**继续把 `update-manifest.json` 同时作为 Release 资产上传（workflow 已这么做），否则主通道的 `assets` 找不到清单，只能退回备用通道。
- 只有正式稳定版会更新稳定的 `update-manifest.json`；预发布版本单独写 `update-manifest-prerelease.json`，App 默认不读。
- 已存在 Tag / Release 不覆盖，旧版本不删除，便于回滚。
- 详见 `docs/UPDATER.md`。

---

## 5. 回滚

发行仓库的历史都在 git 里。回滚稳定清单：

```bash
git clone https://github.com/DrFUT/MindCouncil-Releases.git
cd MindCouncil-Releases
git log --oneline -- update-manifest.json
git revert <commit>
git push origin main
```

不要删 Release，也不要移动 Tag——改清单即可让 App 回到旧版本提示。

---

## 6. 首次正式发行前必须确认

见 `docs/SIGNING-MIGRATION.md`。核心一句：**当前所有已发 APK 都是 debug 证书签名，换正式证书会让老用户无法覆盖安装。** 未确认前，只用 dry-run 验证构建，不发正式版。

---

## 7. 本地验证签名

```bash
apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

期望证书 SHA-256（当前 debug 证书）：

```
78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948
```

换正式证书后，这个值会变，同时 `EXPECTED_CERT_SHA256` 也要更新。
