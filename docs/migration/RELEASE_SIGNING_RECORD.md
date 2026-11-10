# 正式 Release 签名记录（v0.4.0）

> 本文只记录**可公开的身份信息**：别名、算法、密钥长度、有效期、证书指纹、
> 生成时间、备份状态与用途。
>
> **不记录**：keystore / 口令 / 任何 Base64 内容 / 口令文件的正文。
> 泄露本文不会导致签名身份被盗用。

---

## 1. 证书身份

| 项目 | 值 |
|---|---|
| 用途 | 主脑议会 Mind Council 正式发行签名 |
| Keystore 文件名 | `mindcouncil-release.jks`（PKCS12） |
| 别名（alias） | `mindcouncil` |
| 密钥算法 | RSA 3072 位 |
| 签名算法 | SHA256withRSA |
| 证书主体（DN） | `CN=Mind Council Release, OU=Android, O=DrFUT, L=Unknown, ST=Unknown, C=CN` |
| 序列号 | `1681dcd199a66881` |
| 生效时间 | 2026-11-10 14:11:56（本机时区） |
| 失效时间 | 2056-11-02 14:11:56 |
| 有效期 | 10,950 天（约 30 年） |
| **证书 SHA-256 指纹** | `FA:12:D3:15:89:56:04:EE:95:93:A0:D4:D9:0C:E1:59:11:2F:82:B8:B2:51:19:11:A2:A5:68:2A:CA:1C:52:1F` |
| 指纹（小写无分隔，供代码比对） | `fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f` |
| 证书 SHA-1 指纹 | `75:BF:EE:C3:C9:71:43:D6:8E:E7:24:52:7B:B3:3D:73:80:85:C3:CE` |
| 生成时间 | 2026-11-10 |

有效期说明：Google Play 与 Android 系统都要求 targetSdk 34+ 的应用在 2033-10-22 之后
证书仍然有效。本证书到 2056 年，满足要求且留足余量。

---

## 2. 存放位置与备份

| 项目 | 路径 / 状态 |
|---|---|
| 主副本目录 | `C:\Users\Dr.FUT\MindCouncil-Signing\`（**项目目录之外**） |
| Keystore | `C:\Users\Dr.FUT\MindCouncil-Signing\mindcouncil-release.jks`（3,602 字节） |
| 口令文件 | `C:\Users\Dr.FUT\MindCouncil-Signing\keystore-password.txt`（**轮换后应删除**，见 §4） |
| 构建配置 | `C:\Users\Dr.FUT\MindCouncil-Signing\key.properties` |
| 备份 1 | `C:\Users\Dr.FUT\MindCouncil-Signing\backup-20261110\` |
| 备份 2 | `D:\MindCouncil-Signing-Backup-20261110\`（另一块磁盘） |
| 两份备份的 keystore SHA-256 | `57B02AA363663B536477B86A612D9C5D6ECBDB6AEAF08B149005DE1A2FD130C0`（一致） |
| 目录权限 | 已用 `icacls` 移除继承，仅当前用户 `Dr.FUT` 拥有完全控制 |
| 是否进入 Git | **否**。`.gitignore` 已排除 `key.properties`、`*.jks`、`*.keystore`；本记录文件本身不含任何密钥材料 |

### 仍需你亲手完成的两件事（我没有代做，也不会假装做过）

1. **把口令移入密码管理器。** 目前口令以明文保存在 `keystore-password.txt`。
   请把它存进 1Password / Bitwarden 等工具，然后删除该明文文件
   （删除后 keystore 仍然可用，因为 `key.properties` 里也有一份，那份同样建议清理）。
2. **在第二台设备或离线介质上再放一份。** 目前两份备份都在本机两块磁盘上，
   机器损坏会同时失去两份。至少复制一份到 U 盘 / 异地。

口令一旦丢失，**这个签名身份就永久作废**：已发布的版本无法再升级，只能换新包名重来。

---

## 4. 口令轮换（2026-11-10）

**起因**：正式签名配置里的口令曾被意外暴露，需要换口令，但证书必须保留——换证书等于让所有已装用户无法覆盖升级。

**工具**：`tool/rotate_signing_password.ps1`（脚本本身不含任何口令字面量，也不会打印口令）。它做三件事：

1. 把「轮换前」的 keystore 加密备份到另一块磁盘（PBKDF2-HMAC-SHA256 210,000 次 + AES-256-CBC + HMAC-SHA256），写完立刻解密回读、比对 SHA-256；
2. 用 `keytool -storepasswd` 改口令（原口令由 keytool 自己在终端询问，脚本不接触；新口令经掩码输入）；
3. 逐项验证：新口令能开 keystore、别名仍在、证书 SHA-256 仍为 `fa12d315…521f`、私钥能被新口令解开（`keytool -certreq` 真的签出 CSR）、v0.5.0 APK 签名身份不变、Git 未跟踪任何密钥文件。

**必须知道的一条格式限制**：本 keystore 是 **PKCS12**，JDK 在 PKCS12 下**不支持** `-keypasswd`（调用会抛 `UnsupportedOperationException`）。所以「keystore 口令」和「私钥口令」只能是同一个，这不是省略步骤，是格式使然。想要两个不同的口令，只能转成 JKS（密钥保护算法从 AES-256/PBES2 退回 PBEWithMD5AndTripleDES，是安全降级）或换新密钥（破坏所有已装用户的升级路径），两条路都不推荐。

**恢复手段**：`tool/rotate_signing_password.ps1 -RestoreFrom "<备份>.mcks"`，用备份口令把 keystore 还原到轮换前，并校验哈希与备份元信息一致。

**状态**：脚本已通过语法检查与加解密自检（往返一致、错口令拒绝、篡改拒绝、properties 转义）；**实际轮换需由你本机交互执行**，因为新口令不能经过我。

**轮换后必须跟进**：

- GitHub → Settings → Secrets and variables → Actions 更新 `ANDROID_KEYSTORE_PASSWORD` 与 `ANDROID_KEY_PASSWORD`（PKCS12 下两者相同）；
- 旧的明文 keystore 副本（`backup-20261110\`、`D:\MindCouncil-Signing-Backup-20261110\`）仍在用已作废的旧口令保护，建议加密保存或销毁；
- **重要前提**：口令轮换只在「泄露的仅是口令、keystore 文件本身没有外流」时能彻底止损。若文件也可能外流，攻击者早已能解出私钥，那时只有换证书才能真正确认身份安全——而换证书意味着所有用户必须卸载重装。

### 4.1 首次执行的两个误报（已定位并修复）

第一次跑完，脚本报了两条看起来像「签名坏了」的结果，实际都不是真故障：

| 现象 | 真实原因 | 判定 |
|---|---|---|
| `私钥可用新口令解密：FAIL，certreq 失败` | keytool 输出的是 `-----BEGIN NEW CERTIFICATE REQUEST-----`，脚本按 `BEGIN CERTIFICATE REQUEST` 去匹配，少一个 `NEW` 就匹配不上。certreq 本身**退出码 0、CSR 正常签出** | 误报。断言写错，不是私钥问题 |
| `apksigner` 刷 Java `restricted method` WARNING，PowerShell 抛 `NativeCommandError` | JDK 24+ 每次都会往 **stderr** 打 JEP 472 的 native-access 警告（`conscrypt` 加载本地库）。脚本用 `& apksigner ... 2>&1 \| Out-String`，在 `$ErrorActionPreference='Stop'` 下 PowerShell 把 stderr 当成 ErrorRecord，直接终止脚本 | 误报。apksigner **退出码 0**，证书指纹正常输出在 stdout |

判定依据（可复现）：一次性 PKCS12 keystore 上，正确口令下 `certreq` 退出码 0 且 stdout 有 CSR 头，错误口令下退出码 1 且输出 `keystore password was incorrect`；`apksigner verify --print-certs` 分离采集结果为 stdout 351 字节（4 行指纹）+ stderr 432 字节（5 行警告）+ 退出码 0。

**最硬的证据**：用轮换后的 `key.properties` 与 keystore 跑 `flutter build apk --release`，构建成功，产物证书 SHA-256 仍为 `fa12d315…521f`，且与已交付的 `MindCouncil-v0.5.0.apk` **字节完全相同**（`b6ff8edd…7abdec`）。私钥能用新口令解开、能签名，这一点没有疑问。

修法：`certreq` 判定改成 `BEGIN (NEW )?CERTIFICATE REQUEST`；外部程序调用一律只在该次调用期间把 `$ErrorActionPreference` 放成 `Continue`，把 stdout / stderr 分开收集，结论只认 `$LASTEXITCODE` 与 stdout 里的指纹，stderr 仅记录行数作参考。`-RunBuildCheck` 的 `flutter build` 原本有同样的坑，一并修了。

---

## 3. 与历史签名的关系

| 版本 | 签名证书 SHA-256 | 能否覆盖安装 |
|---|---|---|
| v0.1.0 – v0.3.0（以及临时构建的 v0.4.0 迁移桥接版） | `78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948`（debug） | 彼此可以覆盖 |
| v0.5.0 起（正式发行） | `fa12d315…521f`（本文这张） | **不能**覆盖旧版，必须卸载重装 |

因此升级路径固定为：

```
v0.3.0 ──覆盖安装──▶ v0.4.0（debug 签名，带备份功能）
                        │
                        ├─ 在「档案 → 数据备份」导出 .mcbak（记住口令）
                        ├─ 卸载应用（会议记录与 API Key 会被清除）
                        ├─ 安装 v0.5.0（正式签名）
                        └─ 导入 .mcbak，重新填写 API Key
```

v0.4.0 之所以仍然用**历史 debug 证书**签名，就是为了让 v0.3.0 用户能**原地升级**
拿到备份功能——否则用户会先丢掉数据，才看到「该如何备份」。

---

## 4. 代码里的对应常量

| 位置 | 内容 |
|---|---|
| `lib/core/update_config.dart` → `releaseSigningCertificateSha256` | 本文的 SHA-256 小写形式 |
| `lib/core/update_config.dart` → `pinnedSigningCertificateSha256` | 同上（钉扎：清单、APK、本机三者都要等于它） |
| `lib/core/update_config.dart` → `legacyDebugSigningCertificates` | 历史 debug 证书，仅用于**识别迁移场景**，不用于放宽信任 |
| `android/app/build.gradle.kts` | 先读环境变量 `MINDCOUNCIL_KEY_PROPERTIES`，再回退 `android/key.properties` |

本地构建正式签名包的写法：

```bash
export MINDCOUNCIL_KEY_PROPERTIES="$USERPROFILE/MindCouncil-Signing/key.properties"
flutter build apk --release
```

不设这个环境变量时，Gradle 会打印「将使用 debug 签名（仅限自测）」并使用 debug 证书。
这是刻意保留的：迁移桥接版 v0.4.0 就需要用 debug 证书签。

---

## 5. 核验方法（任何人可复现）

```bash
# 1. 读证书指纹
keytool -list -v -keystore mindcouncil-release.jks -alias mindcouncil

# 2. 读 APK 实际签名
apksigner.bat verify --print-certs --verbose MindCouncil-v0.5.0.apk
```

两处的 SHA-256 必须与本文第 1 节一致；APK 还必须是 `v2` 及以上签名方案验证通过。
