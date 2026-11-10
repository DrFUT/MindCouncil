# v0.5.0 迁移验收 · 取证归档

归档时间：2026-11-10
归档目的：为「v0.4.0（旧 debug 签名）→ v0.5.0（正式签名）」的迁移验收保留可复核的原始证据。
归档原则：**只读留证，不改动任何已交付产物**。本目录内的 APK 是从 GitHub Actions artifact 原样复制出来的副本，不是本地重新构建的包。

---

## 1. 来源

| 项 | 值 |
| --- | --- |
| 仓库 | `DrFUT/MindCouncil`（私有源码仓库） |
| Workflow | `.github/workflows/release.yml`（`Release`） |
| 触发方式 | `workflow_dispatch`（手动），`dry_run: true` |
| Run ID | `42802593107` |
| Run 链接 | https://github.com/DrFUT/MindCouncil/actions/runs/42802593107 |
| 提交 SHA | `c48aef2298859c0c680d6928a11d3ee749aaab47`（= 当时 `origin/main`） |
| 提交说明 | `fix(tool): 修正 update_keystore_secret.ps1 的 $tmp 未设置，并让清理不再掩盖真实错误` |
| 创建时间 | 2026-11-10T10:51:01Z |
| 结束时间 | 2026-11-10T10:58:42Z（约 7 分 37 秒） |
| 结论 | `success` |

---

## 2. 目录内容

| 文件 | 说明 | 字节数 |
| --- | --- | --- |
| `MindCouncil-v0.5.0-ci.apk` | CI 用正式证书构建的 v0.5.0 产物，**原样副本** | 55,414,984 |
| `SHA256SUMS.ci.txt` | CI 自己生成的校验和文件 | 89 |
| `update-manifest.ci.json` | CI 自己生成的更新清单 | 4,094 |
| `release-notes.ci.md` | CI 生成的发行说明 | 3,256 |
| `workflow-log-run-42802593107.txt` | 该次运行的完整日志（含 ANSI 颜色码，未做任何清洗） | 154,251 |
| `EVIDENCE.md` | 本文件 | — |
| `MIGRATION_ACCEPTANCE_REPORT.md` | 迁移验收报告 | — |

> `*.apk` 在 `.gitignore` 里被忽略，所以 APK 副本只留在本机、不进 Git。
> 这样做是有意的：把 55 MB 的二进制塞进仓库毫无必要，**字节数和 SHA-256 已经完整固定了它的身份**，任何人拿同一份 artifact 都能复现校验。

---

## 3. CI 产物身份（本次唯一有效的 v0.5.0 CI 哈希）

```
文件:      MindCouncil-v0.5.0.apk
字节数:    55,414,984
SHA-256:   060f9fe01ce120d6f4449d913299a579805628d149b47884a962fcc908ffee6d
```

复验命令与结果：

```bash
$ sha256sum MindCouncil-v0.5.0-ci.apk
060f9fe01ce120d6f4449d913299a579805628d149b47884a962fcc908ffee6d *MindCouncil-v0.5.0-ci.apk
```

与 `SHA256SUMS.ci.txt` 原文逐字符一致：

```
060f9fe01ce120d6f4449d913299a579805628d149b47884a962fcc908ffee6d  MindCouncil-v0.5.0.apk
```

> `*` 前缀只是 `sha256sum` 的二进制模式标记，不是哈希的一部分。

### 3.1 ⚠️ 三个「v0.5.0」不是同一个文件

这是本次最容易搞错的一点，务必分清：

| 文件 | 位置 | 字节数 | SHA-256 | 签名证书 |
| --- | --- | --- | --- | --- |
| **CI 产物** | 本目录 `MindCouncil-v0.5.0-ci.apk` | 55,414,984 | `060f9fe0…ee6d` | `fa12d315…521f` |
| 本地构建 | 项目根 `MindCouncil-v0.5.0.apk` | 55,415,116 | `b6ff8edd…abdec` | `fa12d315…521f` |
| 过渡包 | 项目根 `MindCouncil-Android-Prototype-v0.4.0.apk` | 55,415,116 | `14850f89…6a57` | `78428665…f51948`（旧 debug） |

- 前两个**哈希不同、签名相同**：CI 跑在 JDK 17，本地是 JDK 25，Flutter/AGP 打出来的 zip 条目顺序与压缩结果不保证跨环境一致。Android 官方也从未承诺构建可复现。它俩是「同一个版本、同一个签名、两份不同的字节」。
- 后两个**字节数相同纯属巧合**（同为 55,415,116），签名完全不同，绝不是同一个包。
- **判定规则：凡是引用 CI APK 的地方，一律用 `060f9fe0…ee6d`；凡是引用本地 APK 的地方，一律用 `b6ff8edd…abdec`。两者不可互换、不可交叉填补。**

---

## 4. CI 侧签名与元数据（日志原文摘录）

日志行号为 `workflow-log-run-42802593107.txt` 内行号。

```
744  Base64 长度：4804 字符
745  keystore 已还原：3602 字节，SHA-256 19aaa8f3ea1dd59bdc771c9120a24394663382ab110026d7adca949641a1b6a0
746  keystore 证书 SHA-256=fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f
747  keystore 证书与 EXPECTED_CERT_SHA256 一致。
900  包名=com.***.mind_council 版本=0.5.0(6) minSdk=24
936  证书 SHA-256=fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f
1017 manifest 已生成： 0.5.0 060f9fe01ce120d6f4449d913299a579805628d149b47884a962fcc908ffee6d
 644 00:31 +215: All tests passed!
```

两点说明：

1. 第 745 行的 `19aaa8f3…b6a0` 与本地 keystore 文件的 SHA-256 完全一致 —— 说明从 GitHub Secret 还原出来的就是**同一个 keystore 文件**，不是「看起来能打开」的另一个文件。
2. 第 900 行的 `com.***.mind_council` 是 GitHub 的 Secret 打码行为：`ANDROID_KEY_ALIAS` 的值 `mindcouncil` 本身是 Secret，出现在日志里就被替换成 `***`。真实包名是 `com.mindcouncil.mind_council`，已在 APK 元数据中独立核实（见下）。

---

## 5. apksigner 对本目录 CI APK 的复验（本地重新执行，非引用 CI 日志）

```
$ apksigner verify -v --print-certs MindCouncil-v0.5.0-ci.apk
Verified using v1 scheme (JAR signing): false
Verified using v2 scheme (APK Signature Scheme v2): true
Verified using v3 scheme (APK Signature Scheme v3): false
Number of signers: 1
Signer #1 certificate DN: CN=Mind Council Release, OU=Android, O=DrFUT, L=Unknown, ST=Unknown, C=CN
Signer #1 certificate SHA-256 digest: fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f
Signer #1 certificate SHA-1 digest: 75bfeec3c97143d68ee724527bb33d738085c3ce
Signer #1 certificate MD5 digest: be506a110635ac20900d126ace190142
```

包名/版本：

```
$ aapt2 dump badging MindCouncil-v0.5.0-ci.apk
package: name='com.mindcouncil.mind_council' versionCode='6' versionName='0.5.0'
minSdkVersion:'24'
targetSdkVersion:'36'
application-label:'主脑议会'
```

> 只有 v2 方案、没有 v1（JAR）方案。这在 `minSdk = 24`（Android 7.0）下是合法的：v2 正是 Android 7.0 引入的，7.0 及以上不再需要 v1。任何 Android 6.x 及以下设备都装不上 —— 本来也不在支持范围内。

---

## 6. 发行仓库未被改动

| 检查项 | 结果 |
| --- | --- |
| `DrFUT/MindCouncil-Releases` 的 `main` | `035e6fb3…`，最后提交时间 2026-11-10T05:25:24Z（**早于本次 run 的 10:51Z**） |
| 发行仓库 Release 数量 | `0` |
| 发行仓库 Tag 数量 | `0` |
| 源码仓库 Tag 数量 | `0` |

工作流步骤结论（18 步）：

```
 6. Guard - release requires production signing => skipped
15. Upload dry-run artifacts                   => success
16. Publish to releases repository             => skipped   ← 关键
17. Verify published asset digest              => skipped   ← 关键
```

`Publish` 与 `Verify published asset digest` 双双 `skipped`，`DRY_RUN` 在日志中 15 处均为 `true`。**这次 dry-run 没有向发行仓库写入任何东西**，与上表的外部状态检查互为印证（一个看内部逻辑，一个看外部事实）。

---

## 7. 本次归档没有做的事

- 没有重新构建 APK，也没有用本地 APK 替换 CI APK。
- 没有修改 `SHA256SUMS.ci.txt` / `update-manifest.ci.json` / `release-notes.ci.md` 的任何字节。
- 没有清洗日志中的 ANSI 控制符（保留原始形态，便于任何人重新 grep 校验上述行号）。
- 没有覆盖项目根目录下任何历史 APK（6 个包仍在原位，见报告 §4）。
