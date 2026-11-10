# GitHub Actions 发布密钥接入准备（v0.4.0）

> 本文只说明**要配什么、怎么配**。所有真实值都不在本文、不在仓库、不在任何报告里。
> 我没有替你点过任何一下——下面的命令需要你自己执行。

发布工作流：`.github/workflows/release.yml`（源码仓库 `DrFUT/MindCouncil`）。

---

## 1. 需要配置的 5 个 Secret + 1 个 Variable

在 **`DrFUT/MindCouncil`**（私有源码仓库）→ Settings → Secrets and variables → Actions：

| 名称 | 类型 | 内容 | 用途 |
|---|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | Secret | `mindcouncil-release.jks` 的 Base64 | 在 runner 上还原 keystore（不落盘到仓库） |
| `ANDROID_KEYSTORE_PASSWORD` | Secret | keystore 口令 | 写在临时 `key.properties` 里 |
| `ANDROID_KEY_ALIAS` | Secret | `mindcouncil` | 同上 |
| `ANDROID_KEY_PASSWORD` | Secret | 私钥口令（PKCS12 下与 keystore 口令相同） | 同上 |
| `RELEASES_REPO_TOKEN` | Secret | **fine-grained PAT**，只对 `DrFUT/MindCouncil-Releases` 授予 `Contents: Read and write` | 把 APK 与清单推到发行仓库 |
| `EXPECTED_CERT_SHA256` | **Variable** | `fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f` | 发布前比对签名指纹；不配时工作流只警告不拦截 |

注意 `EXPECTED_CERT_SHA256` 是 **Variable** 不是 Secret：它的值本来就写在
`docs/migration/RELEASE_SIGNING_RECORD.md` 与 `lib/core/update_config.dart` 里，
不算机密；放在 Variable 里才能在日志中直接看到比对过程。

`RELEASES_REPO_TOKEN` **必须**是 fine-grained PAT。不要用账户级 OAuth token
（`gh auth token` 拿到的那个），它拥有你所有仓库的权限，一旦泄露后果远大于一次发行。

---

## 2. 一次性配置步骤

前提：本机已安装 `gh` 并登录（`gh auth status` 通过）。

```powershell
# 1) 生成 keystore 的 Base64，写入临时文件（不要在终端里打印）
$dir = "$env:USERPROFILE\MindCouncil-Signing"
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$dir\mindcouncil-release.jks")) |
  Set-Content -Encoding ascii -NoNewline "$env:TEMP\ks.b64"

# 2) 上传四个 keystore 相关 Secret
gh secret set ANDROID_KEYSTORE_BASE64     --repo DrFUT/MindCouncil < "$env:TEMP\ks.b64"
gh secret set ANDROID_KEY_ALIAS           --repo DrFUT/MindCouncil --body "mindcouncil"
gh secret set ANDROID_KEYSTORE_PASSWORD   --repo DrFUT/MindCouncil   # 交互式粘贴，按下回车后不再回显
gh secret set ANDROID_KEY_PASSWORD        --repo DrFUT/MindCouncil   # PKCS12 下与上面相同

# 3) 上传发行仓库 token
gh secret set RELEASES_REPO_TOKEN         --repo DrFUT/MindCouncil

# 4) 设置固定指纹（Variable）
gh variable set EXPECTED_CERT_SHA256 --repo DrFUT/MindCouncil `
  --body "fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f"

# 5) 删掉临时 Base64 文件
Remove-Item "$env:TEMP\ks.b64" -Force
```

也可以直接运行仓库里的脚本（同样不含任何密钥字面量，运行时才读文件）：

```powershell
pwsh -File tool\setup_release_secrets.ps1 -Repo DrFUT/MindCouncil
```

---

## 3. 配置完怎么验证（不发布）

```powershell
gh workflow run release.yml --repo DrFUT/MindCouncil `
  -f version=0.5.0 -f version_code=6 -f dry_run=true
gh run watch --repo DrFUT/MindCouncil
```

`dry_run=true` 时工作流会：分析 → 测试 → 构建 → 核包名/版本/minSdk →
`apksigner` 读证书并与 `EXPECTED_CERT_SHA256` 比对 → 算 SHA-256 →
生成 `update-manifest.json` → 上传 artifact → **跳过发布** → 清理。

重点看两行日志：

```
证书 SHA-256=fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f
minSdkVersion=24
```

指纹必须是 `fa12d315…521f`。如果是 `78428665…f51948`，说明 runner 用了 debug
证书，即 keystore 没有被正确还原——此时**绝不能**把 dry-run 改成正式发布。

> 已知历史事实：v0.3.0 的 dry-run 里，runner 在没有 `key.properties` 时会自动
> 生成一张临时 debug 证书（指纹 `afff71eb…a9449`），与历史 debug 证书也不相同。
> 这正是工作流里那道「无正式密钥就 `exit 1`」闸门存在的原因。

---

## 4. 正式发布前必须确认的四件事

1. `EXPECTED_CERT_SHA256` 已配置，且 dry-run 日志里比对通过（不是 skipped）；
2. `ANDROID_KEYSTORE_BASE64` 还原出的证书就是 `fa12d315…521f`；
3. 发行仓库里 `SHA256SUMS.txt`、`update-manifest.json` 与 APK 三者 SHA-256 一致
   （工作流最后一步会用 `gh api` 读资产 digest 交叉核对）；
4. **你自己已经在真机上走完** `docs/migration/MIGRATION_GUIDE.md` 的完整流程，
   并且导入后条数与导出前一致。

第 4 条无法由 CI 代劳，也不应该由 CI 代劳——CI 里没有你的会议记录。

---

## 5. 我不打算替代的部分

- 我没有创建这张 PAT，也没有运行 `gh secret set`：那需要你的账户权限，
  而且一旦我误操作，问题会直接体现在"公开发布"上。
- 我没有把口令写进任何脚本、日志、报告或聊天记录；脚本只做"运行期读文件"。
- 我没有触碰发行仓库 `DrFUT/MindCouncil-Releases` 的任何内容。

---

## 6. `ANDROID_KEYSTORE_BASE64` 的两个坑（2026-11-10 实际踩到）

**坑一：keystore 改过口令之后，这个 Secret 立刻失效。**

`keytool -storepasswd` 会把整个 keystore 文件重写（盐和加密参数都换），文件字节全变，
但 GitHub Secret 里存的还是改口令之前那份 Base64。CI 用新口令去开旧文件，必然打不开。
**每次轮换口令后都必须重新上传这个 Secret**（口令那两个 Secret 同理）。

**坑二：复制粘贴会带进 CRLF，`base64 -d` 直接报 `invalid input`。**

```
base64: invalid input        ← 这就是 42795698231 那次运行失败的原因
```

而且它失败得很阴险：`base64 -d` 会先写出半截文件（几十字节），后面的步骤拿到一个
残缺 keystore，要等到打包签名时才炸成一句看不懂的错。

现在的 `release.yml` 已经改成：解码前先 `tr -d ' \t\r\n'` 清洗 → 校验还原体积 →
立刻用口令 `keytool -list` 开一次 → 比对 `EXPECTED_CERT_SHA256`。
任何一步不过都当场失败并说清是哪一环，不再拖到签名步骤。

**重新上传用这个脚本，别手搓：**

```powershell
.\tool\update_keystore_secret.ps1            # 加 -DryRun 只校验不写
```

它做三件事：读文件 → 单行 Base64（不折行、无 BOM、无 CRLF）→ 先自己解回来比对长度再
用标准输入交给 `gh`。Base64 不进命令行参数、不打印。
