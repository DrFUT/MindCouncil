# 签名审计与迁移评估

> 审计时间：2026-11-10　·　审计对象：`mind_council` v0.1.0 / v0.2.0 / v0.2.1
> 结论：**当前所有已发布 APK 使用同一个 Android Debug 证书。正式签名迁移会破坏覆盖安装兼容性，必须先由用户决策。**

---

## 1. 审计事实

| 项目 | 结果 |
|---|---|
| 包名 | `com.mindcouncil.mind_council` |
| 当前版本 | `0.2.1+3`（versionName 0.2.1 / versionCode 3） |
| minSdk / targetSdk | 24 / 36 |
| v0.1.0 / v0.2.0 / v0.2.1 签名证书 | **完全相同** |
| 证书 SHA-256 | `78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948` |
| 证书 DN | `C=US, O=Android, CN=Android Debug` |
| 密钥算法 | 2048-bit RSA，`SHA256withRSA` |
| 证书有效期 | 2026-11-09 → 2056-11-01（30 年） |
| Keystore 位置 | `C:\Users\Dr.FUT\.android\debug.keystore`（**不在项目目录内**） |
| Keystore 别名 | `androiddebugkey`（口令是 Android 公开默认值 `android`） |
| 项目内是否有 keystore | 否。项目内没有 `.jks` / `.keystore` / `key.properties` / `.env` |
| 源码是否硬编码密钥 | 否（已扫描 `lib/` 与 `test/`） |
| release 签名配置 | `android/app/build.gradle.kts` 中 `signingConfig = signingConfigs.getByName("debug")` |

**关键含义**：Android 用签名证书指纹识别「是不是同一个应用」。三个历史包指纹一致，所以能互相覆盖升级。换任何新证书，都会让系统认为是另一个应用。

---

## 2. 为什么这是唯一的硬阻塞点

其他工作（仓库、工作流、更新器、测试）都能并行推进，只有签名不能试错：

- 换证书后，新包无法覆盖安装到已装旧包上，系统报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`。
- 唯一解法是卸载重装，而卸载会同时清掉 `shared_preferences`（会议记录、议员档案、裁定）和 `FlutterSecureStorage`（API Key）。
- 当前 App **没有数据导出 / 导入功能**，卸载等于数据全丢。

所以本报告不替你选，只把三条路摊开。

---

## 3. 三个可选方案

### 方案 A：沿用现有证书，只换口令（兼容优先，过渡用）

做法：把 `~/.android/debug.keystore` 复制为 `mindcouncil-release.jks`，用 `keytool -storepasswd` / `-keypasswd` 改成强口令，alias 保持 `androiddebugkey`。

- **证书指纹不变**（口令只加密私钥，不改变密钥对与证书），已装用户可正常覆盖升级，数据不丢。
- 有效期到 2056 年，短期够用。
- 缺点：证书 DN 仍是 `CN=Android Debug`，公开场合看起来不正式；私钥历史上以公开口令 `android` 存在过，不适合作为长期商业发行身份。

**定位：可以立刻上线更新器并灰度验证，但不标「正式稳定版」，只走 pre-release 通道。**

### 方案 B：生成全新正式证书（干净，但要重装一次）

做法：`keytool -genkeypair` 生成 4096-bit RSA、`CN=Mind Council`、10000 天有效期的专用 keystore。

- 证书干净、可长期维护，符合正式发行要求。
- 缺点：**已装用户必须卸载重装**，本地会议记录与 API Key 全部丢失。
- 缓解：先实现「本地数据导出 / 导入」（JSON 文件），用户导出 → 卸载 → 装新包 → 导入。这是额外一轮开发。

**定位：正式公开发行的正确终点，但需要一次数据迁移动作。**

### 方案 C：双包名并行（互不干扰，但用户要装两个 App）

做法：正式包用新 applicationId（如 `com.mindcouncil.mind_council.release`）+ 新证书；旧包保持原包名 + debug 证书，继续能升级。

- 两套互不影响，正式版干净。
- 缺点：用户手机上有两个图标，数据不互通；更新器要按包名区分；长期维护成本翻倍。

**定位：不推荐。除非你确实需要「保留旧包同时开新线」。**

---

## 4. 推荐路径

**先 A、后 B**：

1. 现在用方案 A 的证书把更新器跑通，发布标记为 **pre-release**，验证「检查 → 下载 → 校验 → 安装」整条链路。这一步你手机上的数据不动、不用重装。
2. 等更新器稳定后，再决定是否做方案 B。若做，先加导出 / 导入，再切 stable 通道，只重装一次。

理由：更新器本身的正确性不依赖证书是否「好看」，用 A 能最快验证；而 B 是一次性、可计划的操作，不该和功能开发绑在一起冒险。

---

## 5. 需要你确认的三件事

1. **签名走 A 还是 B？**（A 不重装；B 要重装一次，建议先加数据导出）
2. **是否授权生成正式 keystore？** 我不会在你确认前生成任何新密钥，也不会改动 `build.gradle.kts` 的签名指向。
3. **`RELEASES_REPO_TOKEN` 怎么给？** 需要一个 **fine-grained PAT**，只勾 `MindCouncil-Releases` 这一个仓库的 `Contents: Read and write`。当前 `gh` 登录的是 OAuth token（`gho_`），scope 覆盖整个账户，**不能**拿它当跨仓库发布令牌。

---

## 6. 在你确认前，我会做什么

- 建立私有源码仓库与公开发行仓库。
- 写好 CI 与发布工作流：没有签名 secrets 时**只做验证构建，不发布**。
- 写完更新器代码与测试，用现有 debug 证书构建验证包。
- 把签名接入点抽成 `key.properties` + `signingConfigs.release`：文件不存在时自动回退 debug，存在时用正式证书——切换只改配置，不改代码。

---

## 7. 安全红线（已执行）

- `debug.keystore` 不上传 GitHub，口令不写入任何文件。
- `.gitignore` 已排除所有 `*.jks` / `*.keystore` / `key.properties` / `.env` / `*.apk` / `build/`。
- 仓库内不出现 API Key、会议记录、用户数据。
- 不卸载你手机上的应用，不删除本地历史 APK。
