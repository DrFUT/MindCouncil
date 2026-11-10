# v0.5.0 正式签名迁移验收报告

日期：2026-11-10
范围：`com.mindcouncil.mind_council` 从 v0.4.0（旧 debug 签名 `78428665…f51948`）迁移到 v0.5.0（正式签名 `fa12d315…521f`）
性质：**只做测试与取证，不发布正式版本**

---

## 0. 结论（先说结论）

**未达到正式迁移发布门槛。**

原因只有一条，但它是决定性的：**本机没有可用的 Android 设备，也没有模拟器**，因此第三、四、五阶段（卸载、安装、导入、冷启动、强停、异常回滚）**一次都没有真机执行过**。

第一、二阶段中不依赖设备的部分已全部完成并通过（证据见同目录 `EVIDENCE.md`）。也就是说：**包是对的、签名是对的、CI 是对的、数据编解码逻辑是对的；但「在真机上把旧版数据搬到新版」这个动作本身还没被验证过。** 这正是迁移最核心的风险所在，不能因为其余项目全绿就当作通过。

代码层面的迁移演练（`test/migration_drill_test.dart` 等 65 项）已全绿，它能挡住逻辑错误，但挡不住设备相关的问题：Android 卸载是否真的清空了 `EncryptedSharedPreferences`、SAF 文件选择器在真实系统上的行为、`PackageInstaller` 与系统安装确认、冷启动时序、厂商 ROM 的差异。这些只能在设备上暴露。

---

## 1. 环境事实（为什么被阻塞）

```
$ adb devices
List of devices attached
                      ← 空，无任何设备

$ ls D:/dev/android-sdk/
build-tools  cmake  cmdline-tools  dl  licenses  ndk  platform-tools  platforms
                      ← 无 emulator 目录

$ ls D:/dev/android-sdk/system-images
                      ← 不存在

$ ls ~/.android/avd
                      ← 不存在
```

| 项 | 值 |
| --- | --- |
| 宿主系统 | Windows 11 家庭版 中文版，build 26100 |
| adb | 存在（`D:/dev/android-sdk/platform-tools/adb.exe`），可用 |
| 连接设备 | **0 台** |
| 模拟器组件 | **未安装** |
| 系统镜像 | **未安装** |
| 现有 AVD | **0 个** |
| HypervisorPresent | `True` |
| VirtualizationFirmwareEnabled | `False` |
| WHPX（Windows Hypervisor Platform）状态 | 查询失败（`Get-WindowsOptionalFeature` 需要管理员权限），**未知** |

模拟器与系统镜像在镜像站**可以下载**（`emulator 37.2.13`、`system-images;android-34;google_apis;x86_64` rev 14、`android-35`/`android-36` 同款），所以不具备的是「已装好的运行环境」，不是「无法获得」。但 x86_64 镜像必须跑在硬件加速上（WHPX / AEHD / HAXM），而 WHPX 是否开启当前查不到；`VirtualizationFirmwareEnabled = False` 也可能只是被已运行的 Hyper-V 抢占后的正常表现，不能据此断定不可用。

---

## 2. 两个 APK 的签名与哈希

| | v0.4.0（过渡包） | v0.5.0（CI 产物） |
| --- | --- | --- |
| 文件 | `MindCouncil-Android-Prototype-v0.4.0.apk` | `MindCouncil-v0.5.0-ci.apk` |
| 字节数 | 55,415,116 | 55,414,984 |
| SHA-256 | `14850f89461814059ab32193f5a8bd0a835f615653c5f33c9483b7d181d36a57` | `060f9fe01ce120d6f4449d913299a579805628d149b47884a962fcc908ffee6d` |
| 包名 | `com.mindcouncil.mind_council` | `com.mindcouncil.mind_council` |
| versionName | `0.4.0` | `0.5.0` |
| versionCode | `5` | `6` |
| minSdk / targetSdk | 24 / 36 | 24 / 36 |
| 签名证书 DN | `C=US, O=Android, CN=Android Debug` | `CN=Mind Council Release, OU=Android, O=DrFUT, C=CN` |
| 证书 SHA-256 | `78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948` | `fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f` |
| 签名方案 | v2（无 v1） | v2（无 v1） |
| signer 数 | 1 | 1 |
| apksigner 退出码 | 0 | 0 |

**包名相同、签名不同** —— 这一条已核实，是本次迁移成立的前提。

### 2.1 一处必须写清的混淆

项目根目录还有一个 `MindCouncil-v0.5.0.apk`：

| 文件 | 字节数 | SHA-256 | 签名 |
| --- | --- | --- | --- |
| `MindCouncil-v0.5.0.apk`（本地构建） | 55,415,116 | `b6ff8edd7ee4fda0baace8f1b0f8b18cebe1443828b1af2d53c8cbd3167abdec` | `fa12d315…521f` |
| `MindCouncil-v0.5.0-ci.apk`（CI 产物） | 55,414,984 | `060f9fe01ce120d6f4449d913299a579805628d149b47884a962fcc908ffee6d` | `fa12d315…521f` |

两者**签名相同、字节不同**（CI 跑 JDK 17，本地 JDK 25，Android 构建不保证跨环境可复现），差 132 字节。
**本次迁移验收一律以 CI 产物为准**，因为要验收的正是「CI 发布出去的那个包」。本地包只作为交叉印证，**没有用它的哈希去替换 CI 的哈希**。

### 2.2 关于「不能覆盖安装」的确定性判定（未实测，但可判定）

v0.4.0 与 v0.5.0：包名相同、签名证书不同、versionCode 由 5 升到 6。
按 Android 平台的安装校验规则，签名不一致时升级安装会被拒绝，报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`。这不是需要真机才能观察到的现象，而是平台的确定性行为——**所以「必须先卸载」是必然要求，不是保守建议**。

本次**没有**尝试任何绕过手段（没有改签名、没有关校验、没有用 root 强推）。卸载是唯一正路。

---

## 3. 逐项验收矩阵

图例：`PASS` 已执行且通过 ｜ `BLOCKED` 因无设备未能执行 ｜ `N/A` 不适用

### 第一阶段 · 证据归档

| # | 项目 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1.1 | 下载 Actions artifact `mindcouncil-dry-run-v0.5.0` | **PASS** | 本地已落地，4 个文件齐全 |
| 1.2 | 保存 APK / SHA256SUMS / Manifest / 日志 | **PASS** | 本目录 5 个文件，字节数与原件一致 |
| 1.3 | 记录 Run ID、提交 SHA、字节数、SHA-256 | **PASS** | `EVIDENCE.md` §1/§3 |
| 1.4 | apksigner 复验 CI APK 证书指纹 | **PASS** | 本地重跑，`fa12d315…521f`，退出码 0 |
| 1.5 | 未将 CI 哈希替换为本地哈希 | **PASS** | `EVIDENCE.md` §3.1 显式区分两份字节 |
| 1.6 | 归档到独立目录，不覆盖历史文件 | **PASS** | 新建 `docs/migration/evidence/v0.5.0-migration-20261110/`；6 个历史 APK 原位未动 |

### 第二阶段 · 迁移前准备

| # | 项目 | 结果 | 说明 |
| --- | --- | --- | --- |
| 2.1 | 检查 v0.4.0 真实签名与包名 | **PASS** | 旧 debug 证书，`versionCode 5` |
| 2.2 | 检查 v0.5.0 CI APK 真实签名与包名 | **PASS** | 正式证书，`versionCode 6` |
| 2.3 | 确认两者包名相同、签名不同 | **PASS** | 见 §2 表格 |
| 2.4 | 检查测试设备与 Android 系统版本 | **BLOCKED** | 无设备、无模拟器（§1） |
| 2.5 | 创建仅用于迁移测试的合成数据 | **BLOCKED** | 需在 App 内操作 |
| 2.6 | 覆盖议员/议题/提案/表决/会议记录/档案/交叉引用 | **BLOCKED** | 同上 |
| 2.7 | 用 v0.4.0 的数据备份功能导出 `.mcbak` | **BLOCKED** | 需在设备上走「档案 → 数据备份」UI |
| 2.8 | 复制到 App 私有目录之外并计算 SHA-256 | **BLOCKED** | 依赖 2.7 |
| 2.9 | 解密回读并核对数据完整性 | **BLOCKED** | 依赖 2.7 |

### 第三阶段 · 卸载和安装

| # | 项目 | 结果 | 说明 |
| --- | --- | --- | --- |
| 3.1 | 记录 v0.4.0 安装前版本/签名/数据状态 | **BLOCKED** | — |
| 3.2 | 确认 `.mcbak` 位于独立存储位置 | **BLOCKED** | 依赖 2.7 |
| 3.3 | 卸载 v0.4.0 | **BLOCKED** | — |
| 3.4 | 安装 CI 产出的 v0.5.0 APK | **BLOCKED** | — |
| 3.5 | 验证包名、版本号、versionCode、正式签名 | **BLOCKED** | APK 静态元数据已验（§2），但**安装态未验** |
| 3.6 | 未通过改签名/绕过系统机制实现覆盖安装 | **PASS**（约束遵守） | 全程未尝试任何绕过手段 |

### 第四阶段 · 数据恢复验收

| # | 项目 | 结果 |
| --- | --- | --- |
| 4.1 | 用 v0.5.0 导入合成 `.mcbak` | **BLOCKED** |
| 4.2 | 核对全部数据条数 | **BLOCKED** |
| 4.3 | 核对议员/议题/提案/表决/会议记录之间的引用关系 | **BLOCKED** |
| 4.4 | 核对 ID 唯一性 | **BLOCKED** |
| 4.5 | 核对 API Key 没有进入备份 | **BLOCKED** |
| 4.6 | 强制停止 App 后冷启动 | **BLOCKED** |
| 4.7 | 再次核对无丢失、无重复、未被默认播种覆盖 | **BLOCKED** |
| 4.8 | 记录导入前后数据摘要 | **BLOCKED** |

### 第五阶段 · 异常与回滚

| # | 场景 | 设备实测 | 自动化逻辑测试 |
| --- | --- | --- | --- |
| 5.1 | 错误密码 | **BLOCKED** | **PASS** —「口令错误」用例，拒绝且不动盘上数据 |
| 5.2 | 损坏的备份文件 | **BLOCKED** | **PASS** — 密文截断 / 密文改动但摘要同步伪造 / 篡改头部条数 / salt 与 nonce 长度非法 / 超体积 / 包名不符，共 6 项全拒绝 |
| 5.3 | 不兼容的 schemaVersion | **BLOCKED** | **PASS** —「来自更高数据版本的备份被拒绝」 |
| 5.4 | 导入中断 | **BLOCKED** | **PASS** —「写新数据失败 → 原数据完好无损」、「回读校验失败 → 同样回滚」、「上次导入没走完时，启动能恢复导入前的数据」、「回滚也失败时提示不得漏出底层异常」 |
| 5.5 | 回滚恢复 | **BLOCKED** | **PASS** — 回滚日志 `mind_council.import.journal.v1` 在成功后清空、失败时保留以便下次启动重试；「日志记录原本就没有数据时，恢复成空状态而不是写坏 JSON」 |

> 这一列的 `PASS` 只覆盖「逻辑与数据安全」，**不覆盖真实设备上的进程被杀、磁盘写满、系统级中断**。两者不可互相替代。

---

## 4. 逻辑层已通过的证据（本次实跑）

```
$ flutter test test/migration_drill_test.dart test/backup_crypto_test.dart \
                 test/backup_import_test.dart test/backup_service_test.dart
00:02 +65: All tests passed!
exit=0
```

其中 `migration_drill_test.dart` 的演练链路与本次验收目标同构：

1. 走真实产品路径造数据：`init()` 播种 3 场 → `createIssue()` × 2（complex / simple 两种复杂度）→ `judgeSession()` 采纳 + 暂缓 → 议员改名 + 改说话风格 → 落盘
2. 加密导出 `.mcbak`
3. 模拟卸载：`prefs.clear()`，确认读不到任何数据
4. 新装首次启动：确认**会重新播种 3 场示例会议**（这正是导入前必须覆盖掉的危险状态）
5. 导入：`imported.sessions = 5`、`replaced.sessions = 3`
6. 逐字段比对：迁移前后状态 `deepEquals` 相等（仅 `lastUpdated` 豁免，因为导入时按设计写成导入时间）
7. 二次冷启动：仍为 5 场，仍逐字段相等，`schemaVersion` 未变
8. 另外两项：导入后状态满足「不再被播种」的两个前提（`seeded == true`、`members` 非空）；导入后再导出，内容一致但密文不同

**局限必须说清**：这一演练跑在 `SharedPreferences` mock 上，用的是 `fastCrypto()`（低迭代次数的 PBKDF2），**不是真实的 21 万次 PBKDF2，也没有真实文件 I/O**。它能证明「导入语义与引用关系正确」，不能证明「真机上 21 万次派生 + SAF 文件读写在合理时间内完成」。

---

## 5. `.mcbak` 完整性证据

**本轮没有产出真实的 `.mcbak` 文件。** 因为导出动作发生在 App 的「档案 → 数据备份」界面里，没有设备就无法触发。

已在代码与测试层面确认的边界（来自 `test/backup_service_test.dart` / `backup_crypto_test.dart` / `backup_import_test.dart`）：

- 格式：三行纯文本 `MCBAK/1` + base64(header) + base64(cipher‖GCM tag)
- KDF：PBKDF2-HMAC-SHA256 210,000 次；加密 AES-256-GCM
- AAD：header 剔除 `cipherLength` / `cipherSha256` 后的序列化 —— 头部字段受认证保护，篡改即解密失败
- 导出后**立刻回读解密 + `deepEquals` 自检**，不通过就报失败（不给用户一个打不开的备份）
- 备份里**不含 API Key**（测试「只恢复非敏感字段，且不伪造 API Key」覆盖）
- 导入是**整体替换不合并**（合并在 6 处引用上静默重映射 ID，会让「谁说的」不可信）

这些是「设计如此、代码如此、测试如此」，**但本轮没有在真机上拿一个真实文件核对 SHA-256，所以这一项标 BLOCKED，不标 PASS。**

---

## 6. 数据条数与引用关系核对

**未执行（BLOCKED）**，无设备。

逻辑层已核对过的引用关系（`backup_service_test.dart` 载荷校验组）：

- 表决引用了本会议内不存在的发言 → 拒绝
- 决议引用了不存在的会议 → 拒绝
- 提案引用了不存在的会议 → 拒绝
- 会议 id 重复 → 拒绝
- 备份头声明的条数与载荷不一致 → 拒绝
- 历史引用缺失 → **只告警，不阻止导入**（老数据允许存在断链，但会提示）

---

## 7. 未解决问题

1. **【阻塞性】无可用 Android 设备或模拟器。** 第三至五阶段的设备实测为零。这是本报告结论为「未达门槛」的唯一原因。
2. **`MIGRATION_GUIDE.md` 的完整七步迁移流程从未端到端走过。** 手册写得再细，没跑过就只是文档。
3. **CI 与本地构建不可复现（差 132 字节）。** 不影响签名与安全（哈希来自 CI 自己的产物、内部自洽），但意味着「本地复现出与发行包相同的字节」这个校验手段用不上，只能靠哈希比对。
4. **口令处置还需用户手动收尾：** 新口令入密码管理器后删掉 `keystore-password.txt`；`backup-20261110\` 与 `D:\MindCouncil-Signing-Backup-*` 里的旧明文 keystore 副本仍用已作废的旧口令，建议加密或销毁。
5. **仓库里还没有 v0.5.0 的正式 Tag 和 Release**（发行仓库 Release 0 / Tag 0，源码仓库 Tag 0）—— 这是预期状态，等授权后才有。

---

## 8. 解除阻塞的两条路

### 路线 A：真机（推荐）

任意 Android 7.0+ 手机，开「开发者选项 → USB 调试」，USB 连上后 `adb devices` 能看到设备即可。

优点：这是**真实的迁移场景**，能暴露厂商 ROM 差异、真实 SAF 行为、真实卸载清理效果。验收结论才算数。
代价：需要用户动手插线。

### 路线 B：模拟器

我可以装 `emulator 37.2.13` + `system-images;android-34;google_apis;x86_64`（rev 14），建 AVD 后跑完整流程。

优点：不需要额外硬件。
代价与风险：
- 下载约 2.5 GB（走镜像站 + 代理）
- x86_64 镜像**必须**跑在硬件加速上。`HypervisorPresent = True` 但 WHPX 功能开关查不到（`Get-WindowsOptionalFeature` 要管理员权限）。若 WHPX 未开，需要管理员开「Windows 虚拟机监控程序平台」并重启；否则模拟器要么起不来，要么慢到无法完成冷启动测试。
- 模拟器的卸载行为、SAF 行为与真机有差异，**验收说服力弱于真机**。

**当前决定：暂不执行。** 用户于本轮明确选择保持现状 —— 不接真机、也不装模拟器。

因此第三至五阶段维持 `BLOCKED`，本轮验收到此为止：证据已归档、报告已出、结论明确记为「未达发布门槛」。此状态在设备就绪前不会改变，也**不会以任何形式被标成通过**。

恢复条件：任意一条路线可用时，从第二阶段第 4 项起继续，无需重做第一、二阶段（证据与结论仍然有效，除非期间又出过新的 CI 产物）。在此之前我不会下载 2.5 GB 组件、不会改系统功能开关。

---

## 9. 安全边界遵守情况

| 约束 | 遵守 |
| --- | --- |
| 不使用真实用户数据进行首次迁移测试 | ✅ 全程未接触任何真实用户数据；合成数据的创建因无设备尚未开始 |
| 不删除旧 APK | ✅ 6 个历史 APK 全部在原位，字节数未变 |
| 不删除旧 debug keystore | ✅ `C:\Users\Dr.FUT\.android\debug.keystore` 未动 |
| 不修改正式签名证书 | ✅ keystore 与 `key.properties` 本轮零改动 |
| 不发布 Release | ✅ 发行仓库 Release 0 / Tag 0，`main` 仍为 `035e6fb3…`（早于本次 run） |
| 不创建 v0.5.0 Tag | ✅ 源码仓库 Tag 0 |
| 不覆盖 GitHub 发行资产 | ✅ 发行仓库无任何资产可覆盖 |
| 不提交密码 / keystore / Base64 / API Key / 用户数据 | ✅ 本轮只新增 Markdown 与 APK 副本；APK 被 `.gitignore` 忽略 |
| 不丢失未提交工作 | ✅ 开工前工作区干净，`HEAD = c48aef2 = origin/main` |

---

## 10. 下一步

**结论：暂不申请正式发布授权。**

不是因为包有问题（包、签名、CI、数据逻辑都通过了），而是因为「把旧数据搬到新签名版本」这个动作从未在真机上发生过一次。这是迁移风险最集中、也最容易出事的环节，跳过它发布，等于把风险直接交给用户。

请先指定路线 A 或 B。设备就绪后，我会按第二阶段第 4 项起逐项执行，完成后出最终版报告，再谈授权。
