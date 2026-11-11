# 主脑议会 Mind Council — Android 软件原型 v0.5.1

> **📥 下载 v0.5.1 正式版（默认入口）**
>
> **从这里装 App**：[GitHub Release v0.5.1](https://github.com/DrFUT/MindCouncil-Releases/releases/tag/v0.5.1)
> APK 直链：[MindCouncil-v0.5.1.apk](https://github.com/DrFUT/MindCouncil-Releases/releases/download/v0.5.1/MindCouncil-v0.5.1.apk)
> 公开发行仓库：[DrFUT/MindCouncil-Releases](https://github.com/DrFUT/MindCouncil-Releases)
>
> 本包由 GitHub Actions 用正式证书 `fa12d315…521f` 构建。**最终体积与 SHA-256 以该 Release 页的 `SHA256SUMS.txt` / `update-manifest.json` 为准**：CI 构建在 APK 签名块层面不可复现，不能用任何本地构建哈希代替。
>
> **v0.5.0 可直接覆盖升级**（同一张正式证书，无需卸载、无需备份）。v0.4.0 及更早的 Debug 签名版本仍需先备份 → 卸载 → 安装 → 恢复，见 §0.2。
>
> ⚠️ §0.1 记录的是 **v0.5.0** 两份 APK 的哈希：正式发行 `a787287e…5767`、本地构建归档 `b6ff8edd…abdec`。项目根目录的 `MindCouncil-v0.5.0.apk` 是后者，**既不是 v0.5.1 发行包，也不是 v0.5.0 发行包**；保留用于取证，不覆盖、不删除。

> 一款「个人 AI 决策辅助议会」原型：用户提出问题，多位拥有不同人格的议员独立分析、交叉质疑、保留分歧，由议长归纳，最终**由用户裁定**。
>
> **v0.5.1 只做一件事**：修复应用内「检查更新」的网络兼容性。更新清单改为 **GitHub API 优先**（`releases/latest` → Release 资产 → Contents 接口兜底），原 Raw 地址仅作备用；网络失败明确报错，不再误报「已是最新」。SHA-256 / 包名 / versionCode / 签名证书校验与 PackageInstaller 系统确认全部保留，另加清单↔Release 元数据交叉校验。详见 `docs/UPDATER.md` 与 `docs/release-notes/v0.5.1.md`。**真机应用内升级验收尚未执行**，见 §16.6。
>
> **v0.5.0 只做一件事**：给这个 App 换上一条**能长期用下去的正式签名身份**，并且保证换签名的过程中**你的历史会议记录不会丢**。为此新增了「加密备份导出 / 导入」（档案 → 数据备份），并因为签名变了，**v0.4.0 及更早的旧 Debug 签名版本不能直接覆盖安装**——必须先导出 `.mcbak`、卸载旧版、装 v0.5.0、再导入备份（完整四步见 §0.2 与 `docs/migration/MIGRATION_GUIDE.md`）。**真机迁移尚未验收**，详见 §0.2。
>
> 为什么不能直接覆盖安装：Android 只允许签名相同的 APK 覆盖升级，这是系统级保护，没有绕过办法（除非 root）。前四个版本用的是 Flutter 默认 debug 证书，那张证书不能作为长期发行身份。所以这次拆成两步——**v0.4.0 保持旧证书**（能覆盖 v0.3.0，负责把数据导出来），**v0.5.0 换正式证书**（负责从今往后的所有版本，可以一直覆盖升级）。
>
> **v0.3.0 的发行链全部保留**：私有源码仓库 + 公开发行仓库 + GitHub Actions 自动构建签名发布 + App 内更新器（档案 → 关于主脑议会 → 软件更新）。更新器不做「静默升级」：检查 → 你看更新日志 → 你点下载 → 五层校验（体积 / SHA-256 / 包名 / versionCode / 签名证书）→ 交给**系统安装程序**，由系统的确认界面决定装不装。任何一层校验不过就停在那里，不会「跳过继续装」。唯一的变化是钉扎的证书指纹换成了正式证书，并且遇到「本机是旧 debug 证书」时会明确提示「需要迁移」而不是报签名冲突。
>
> v0.1.0 的本地模拟议事、v0.2.0 的真实 AI 议事、v0.2.1 的表决卡**全部保留，没有重写**。**默认仍是模拟议事**；只有你在「模型配置」里填好服务地址、密钥、模型名，并显式切到「真实 AI 议事」，才会把议题文本发给那个服务。
>
> **权力边界（未改动）**：无论模拟还是真实 AI，议会都只提供建议，最终决定权始终属于用户；不自动付款、不发送消息、不执行现实操作、不读取其它 App 的私人数据；AI 立场是模型生成的观点，不代表客观事实或统计投票结果。
>
> ✅ **签名已迁移（v0.5.0）**：正式发布证书 RSA 3072 / SHA256withRSA，`CN=Mind Council Release`，有效期至 2056-11-02，SHA-256 `fa12d315…521f`。私钥在项目目录之外，不入 Git、不上发行仓库，口令只在你自己的密码管理器里（见 `docs/migration/RELEASE_SIGNING_RECORD.md`，该文档只记录公开身份信息，不含任何口令）。

---

## 0. 安装与运行

### 0.1 两份 v0.5.0 APK：用途不同，哈希不同

| | **① 正式发行（默认下载入口）** | **② 本地构建归档（仅留档，不对外分发）** |
|---|---|---|
| 位置 | [GitHub Release v0.5.0](https://github.com/DrFUT/MindCouncil-Releases/releases/tag/v0.5.0) → [APK 直链](https://github.com/DrFUT/MindCouncil-Releases/releases/download/v0.5.0/MindCouncil-v0.5.0.apk) | 项目根目录 `MindCouncil-v0.5.0.apk` |
| 用途 | **给用户的安装包**；GitHub Actions 正式发布时构建、校验并上传 | 本机历史构建产物，保留用于取证与回退，**不覆盖、不删除、不移动** |
| 文件大小 | **55,414,984 字节** | **55,415,116 字节** |
| SHA-256 | `a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767` | `b6ff8edd7ee4fda0baace8f1b0f8b18cebe1443828b1af2d53c8cbd3167abdec` |
| 包名 / 版本 | `com.mindcouncil.mind_council` / `0.5.0` / `versionCode 6` | 同左 |
| 签名证书 | `fa12d315…521f`（正式证书） | **同一张**正式证书 `fa12d315…521f` |

两份包**载荷逐字节相同，但文件 SHA-256 不同**：Android / Flutter 构建在 APK 签名块层面不可复现，差异全部落在 8,184 字节的签名块内（取证见 `docs/migration/evidence/v0.5.0-release-20261111/RELEASE_VERIFICATION.md`）。**校验公开发行包一律用 `a787287e…5767`，校验本地归档一律用 `b6ff8edd…abdec`，绝不可互换。**

### 0.2 ⚠️ 升级前必读（签名迁移，风险未消除）

- **v0.5.0 是首个采用独立正式 Android Release 签名证书的版本**（RSA 3072 / SHA256withRSA，`CN=Mind Council Release`）。
- **v0.4.0 及之前的旧 Debug 签名版本不能直接覆盖安装**：同包名 + 签名不同 + versionCode 升级 ⇒ Android 报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`。这是系统级保护，没有绕过办法。
- 升级顺序不可颠倒：**① 在旧版导出 `.mcbak` 加密备份 → ② 卸载旧版 → ③ 安装 v0.5.0 → ④ 导入备份**。备份不含 API Key，导入后需重填。
- **真机上的卸载、安装、导入、冷启动和异常回滚尚未完成验收**（本机无 Android 设备 / 模拟器）。代码层 65 项备份迁移自动化测试通过，不等于真机通过；这项在 §16.5 记为 ⬜ 未执行，**不是 PASS**。用户已知悉并接受该风险后授权发布。
- 完整手册见 `docs/migration/MIGRATION_GUIDE.md`，验收状态见 `docs/migration/evidence/v0.5.0-migration-20261110/MIGRATION_ACCEPTANCE_REPORT.md`。

### 0.3 版本与环境信息

| 项目 | 内容 |
|---|---|
| **v0.4.0 迁移中转包** | `MindCouncil-Android-Prototype-v0.4.0.apk`（55,415,116 字节，**仍是旧 debug 证书**，用于覆盖 v0.3.0 导出备份） |
| v0.3.0 安装包 | `MindCouncil-Android-Prototype-v0.3.0.apk`（**保留未改动**，SHA-256 `0cb00107…8a47e5`） |
| v0.2.1 安装包 | `MindCouncil-Android-Prototype-v0.2.1.apk`（**保留未改动**，SHA-256 `c7f126ce…98618bc7`） |
| v0.2.0 安装包 | `MindCouncil-Android-Prototype-v0.2.0.apk`（**保留未改动**，SHA-256 `b5a979f8…24ae3357`） |
| v0.1.0 安装包 | `MindCouncil-Android-Prototype-v0.1.0.apk`（**保留未改动**，SHA-256 `0573dfa1…5f0bf2cac`） |
| 包名 | `com.mindcouncil.mind_council`（全程未变，所以数据能接上） |
| 版本 | **v0.5.1 = `0.5.1+7`（`versionCode 7`）**；v0.5.0 = `0.5.0+6`（`versionCode 6`）；v0.4.0 = `0.4.0+5`（`versionCode 5`） |
| 应用名 | 主脑议会 |
| 最低系统 | Android 7.0+（`minSdk 24`；`targetSdk / compileSdk 36`） |
| 支持 ABI | `arm64-v8a` / `armeabi-v7a` / `x86_64` |
| APK 签名（v0.5.0，两份包同一张证书） | v2 签名有效；`CN=Mind Council Release` / RSA 3072 / SHA-256 `fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f` |
| SHA-256（**v0.5.1 正式发行包**） | 由 CI 生成并写入该 Release 页的 `SHA256SUMS.txt` 与 `update-manifest.json`，**发布后以该处为准**（不预填、不猜测，也不用本地构建哈希代替） |
| SHA-256（**v0.5.0 正式发行包**） | `a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767` |
| SHA-256（**本地构建归档**） | `b6ff8edd7ee4fda0baace8f1b0f8b18cebe1443828b1af2d53c8cbd3167abdec` |
| SHA-256（v0.4.0） | `14850f89461814059ab32193f5a8bd0a835f615653c5f33c9483b7d181d36a57` |
| 安装（v0.5.1） | [Release v0.5.1](https://github.com/DrFUT/MindCouncil-Releases/releases/tag/v0.5.1) 下载，或在 v0.5.0 里走应用内更新。**同一张正式证书，可直接覆盖升级**，不需要卸载或备份 |
| 安装（v0.5.0） | 从 §0.1 的**公开 Release** 下载。**必须先卸载旧版**（`adb uninstall com.mindcouncil.mind_council`），卸载前先导出 `.mcbak`，装完再导入。完整四步见 §0.2 |
| 权限 | `INTERNET` + `REQUEST_INSTALL_PACKAGES`（应用内更新必需）+ AndroidX 自动生成的 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`；备份走系统文件选择器（SAF），**不需要**存储权限 |


> **`INTERNET` 权限说明**：v0.1.0 release 包刻意不申请网络权限；v0.2.0 为支持用户自己配置的 OpenAI-compatible 模型服务，在 `android/app/src/main/AndroidManifest.xml` 中补上该权限。它**只用于**访问用户在配置页填写的地址；默认的模拟议事完全离线，不发请求。`DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` 是 AndroidX Core 为动态广播接收器自动加入的签名级权限，不涉及网络、位置、通讯录或任何私人数据。

首次启动会写入**示例数据**（3 场模拟会议、5 项提案、7 位角色、3 位临时专家、3 个委员会），打开 App 即可看到完整界面与档案内容。示例会议中 1 场已裁定、2 场待裁定。

---

## 1. 本次环境检查与处理

| 检查项 | 结果 |
|---|---|
| 工作目录 | `D:\workbuddy-homework\TXcloud-Jb\DEMO-1`，初始为空；父目录的审计文档与 Lumora 相关文件**未改动** |
| Flutter / Dart | 初始**未安装**。自行下载官方稳定版 **Flutter 3.47.9 / Dart 3.13.7** 至 `D:\dev\flutter` |
| 下载源 | Google 源单连接被限速，改用 Flutter 中国镜像 `storage.flutter-io.cn` / `pub.flutter-io.cn` |
| Java | JDK 25（`D:\jdk`） |
| Android SDK | 初始**未安装**。自行安装 `cmdline-tools` + `platform-tools` + `platforms;android-35/36` + `build-tools;35.0.0/36.0.0` 至 `D:\dev\android-sdk`；v0.2.0 首次构建时 Gradle 又自动补装 `platforms;android-34`（`flutter_secure_storage` 插件的 compileSdk 要求） |
| 复用项目 | 没有可复用的 Flutter 项目；v0.1.0 新建独立目录 `mind_council/`；**v0.2.0 不重建项目、不推翻架构、不删除 v0.1.0 功能** |
| Gradle 发行包 | wrapper 从 `services.gradle.org` 下载 `gradle-9.3.1-all.zip` 超时；用华为云镜像预置完整包到 wrapper 缓存 |
| Gradle 网络 | wrapper / daemon 的 JVM 不读 shell 代理变量，故在**用户级** `~/.gradle/gradle.properties` 配置 `systemProp.*` 代理（不污染项目源码） |
| pub 缓存跨盘符 | 插件源码在 C:、项目在 D:，Kotlin 增量缓存报 `different roots`；`PUB_CACHE` 迁到 `D:/dev/pub-cache` 并设 `kotlin.incremental=false` |
| v0.2.0 依赖 | 新增 `http 1.6.0`、`flutter_secure_storage 9.2.4`；未引入状态管理 / 路由 / 代码生成等大型依赖 |
| v0.2.0 构建阻塞 | 首次构建报 `Connect to 127.0.0.1:11337 … Connection refused`，导致 `flutter_secure_storage` 需要的 `com.android.tools.build:gradle:8.5.1` 无法解析 → 检查发现本机代理端口已变为 `7897`（Clash Verge mixed-port），更新用户级 Gradle 代理端口并重启 daemon 后构建通过 |
| JDK 警告 | JDK 25 下 Gradle / Kotlin / apksigner 输出 `restricted method` 警告；插件编译输出 `源值 8 已过时` 警告。均不影响构建与签名结果 |
| v0.2.1 构建 | 只动 Dart 代码与资源，没加依赖；增量构建 debug 27.8s / release 28.3s，用户级 Gradle 代理 `7897` 仍有效 |

> 工具链装在 `D:\dev\` 而非工作区；用户级 Gradle 配置仅存放本机代理参数，不含任何密钥。

---

## 2. 项目目录说明

```
mind_council/
├── lib/                              # 74 个 Dart 文件，约 17,785 行
│   ├── main.dart                     # 入口：先恢复本地数据再渲染
│   ├── app/                          # MaterialApp、InheritedNotifier 状态注入、跳转
│   ├── core/                         # 常量（版本 / 存储键 / 权力边界 / AI 标识）、JSON 容错、id
│   ├── models/                       # v0.1.0 十个模型 + v0.2.0 ai_config/ai_deliberation + v0.2.1 vote_record
│   ├── data/                         # 种子数据、3 个完整模拟议题脚本 + 通用流程
│   ├── services/
│   │   ├── interfaces.dart           # 5 个抽象接口（v0.1.0 契约保持不变）
│   │   ├── mock_*.dart               # 5 个 Mock 实现（默认路径）
│   │   ├── storage_service.dart      # shared_preferences 整份 JSON 持久化
│   │   ├── council_controller.dart   # 状态中心 + 模拟/真实双引擎调度 + 全部写操作
│   │   ├── secure_store.dart         # v0.2.0：安全存储抽象 + Android 实现 + 测试内存实现
│   │   ├── ai_config_service.dart    # v0.2.0：非敏感配置与 API Key 严格分离
│   │   ├── openai_model_provider.dart# v0.2.0：统一网络网关 + 错误分类 + 连接测试
│   │   ├── persona_prompts.dart      # v0.2.0/v0.2.1：议员人格提示词 + 表决 JSON 协议
│   │   ├── real_council_orchestrator.dart  # v0.2.0：动态调度与预算
│   │   ├── real_deliberation_service.dart  # v0.2.0/v0.2.1：事件流执行 + 表决解析
│   │   ├── chair_report_parser.dart  # v0.2.0/v0.2.1：结构化报告 + 引用真实投票
│   │   └── vote_record_parser.dart   # v0.2.1：表决 JSON 解析与兜底（不推断立场）
│   ├── theme/ widgets/               # 深色 Material 3、像素角色、通用 UI、发言卡、表决卡
│   └── features/
│       ├── home/ council/ proposals/ members/ archive/ create_issue/ shell/
│       └── settings/ai_config_page.dart   # v0.2.0：模型配置页
├── assets/mindlings/                 # 56 张原创像素角色 PNG + manifest.json
├── tooling/                          # 像素角色 / 桌面图标生成器（纯 Python 标准库）
├── test/                             # 14 组测试、215 项（含 backup_* 五组 + 迁移演练）
├── docs/                             # 更新器协议 + migration/（盘点、签名记录、迁移手册、CI Secrets）
├── tool/                             # 清单校验器 + GitHub Secrets 配置脚本
├── android/                          # Flutter 生成的 Android 工程（main manifest 补 INTERNET / REQUEST_INSTALL_PACKAGES）
├── MindCouncil-Android-Prototype-v0.1.0.apk   # v0.1.0 交付包（保留）
├── MindCouncil-Android-Prototype-v0.2.0.apk   # v0.2.0 交付包（保留）
├── MindCouncil-Android-Prototype-v0.2.1.apk   # v0.2.1 交付包（保留）
├── MindCouncil-Android-Prototype-v0.3.0.apk   # v0.3.0 交付包（保留）
├── MindCouncil-Android-Prototype-v0.4.0.apk   # v0.4.0 迁移中转包（旧 debug 签名）
├── MindCouncil-v0.5.0.apk             # v0.5.0【本地构建归档】，非公开 Release 文件；正式发行见 §0.1
└── README.md
```

**数据模型**：v0.1.0 的 `CouncilMember`、`Expert`、`Committee`、`CouncilSession`、`AgendaItem`、`Speech`、`Proposal`、`Decision`、`UserJudgment`、`InteractionMode` 全部保留并向后兼容；v0.2.0 新增 `AiConfig`、`RunBudget`、`ModelReply`、`ConnectionTestResult`、`ModelException`、`AiRunMeta`、`ChairView`、`ChairOption`、`ChairReport`、`DeliberationPlan`、`DeliberationEvent` 与 `SessionRunStatus` 等枚举；v0.2.1 新增 `VoteStance`、`VoteRecord`、`VoteReference`，并在 `CouncilSession` 上加可选的 `votes`。

**依赖**：`shared_preferences`（本地状态）+ `http`（统一网络请求）+ `flutter_secure_storage`（Android 安全存储）。模型仍手写 `toJson/fromJson`，未引入 `build_runner`。

---

## 3. 已实现功能清单

### v0.1.0 保留功能（六个模块 / 五个底部导航）
- **首页**：主脑核心像素角色、欢迎区、议会状态、待处理数量、三种交互模式切换与规则说明、发起新议题、待裁定会议 / 待审阅提案、最近会议、近期决议、权力边界提示；v0.2.0 新增「议事引擎」入口卡片。
- **议会**：模式切换、当前 / 历史会议分段、参与议员头像、议程、复杂度与轮数、发起会议；v0.2.0 新增模型配置入口、真实议事实时状态块。
- **会议详情**：逐条发言（角色 / 姓名 / 职位 / 立场 / 阶段 / 质疑对象）、议长总结、保留的不同意见、最终建议、采纳 / 拒绝 / 暂缓裁定、逐条重播；v0.2.0 新增运行阶段 / 模型用量 / 调度依据 / 失败重试 / 取消 / 结构化议长报告。
- **提案 / 议员 / 档案 / 创建议题**：状态筛选、议员档案编辑（新增 4 个可编辑人格维度）、决议归档、示例议题、自动 / 手动匹配、提交后进入会议详情。
- **核心闭环**：创建议题 → 匹配议员 → 独立观点 → 交叉质疑 →（复杂议题）补充质询 / 专家 / 委员会 → 议长总结 → 保留少数意见 → 建议 → 用户裁定 → 档案 → 重启后可见。模拟与真实 AI 两条路径共用同一套记录结构与裁定入口。

### v0.2.0 新增功能
- **模型配置页**：API Base URL、API Key、Model、供应商标签、超时秒数；保存 / 删除配置；**连接测试真正请求一次模型**（成功返回模型回显，失败返回安全错误分类），绝不用模拟结果伪装成功。
- **真实 AI 引擎开关**：默认 `AiEngineMode.simulation`；用户显式切换后才走真实模型路径。模拟会议标注「模拟议事 · 本地脚本，未调用真实 AI」，真实会议标注「真实 AI 议事 · 已调用大模型」+ 模型生成免责声明 + AI 立场不代表投票结果。
- **议员独立思考**：每位议员的系统提示词由其档案动态生成（姓名、职位、人格、专业领域、思维倾向、分析方法、风险偏好、发言风格、权限边界）；**独立分析阶段的 user 提示词只含议题**，看不到其他议员答案；交叉质疑 / 回应阶段才传入可见发言；编辑议员人格后下一次议事立即生效。
- **动态辩论调度**：按领域关键词、风险词、题面长度与转折词评估复杂度；简单议题 1 位议员 1 轮、标准议题 2 轮（独立分析 + 交叉质疑）、复杂议题 3 轮（回应 / 修正观点 / 专家补充研究）；不为凑人数或轮数强行召集；风险 / 复杂议题锁定监察议员；生成可查看的调度依据与调用 / Token / 时间预算。
- **结构化议长报告**：议题概述、参与议员核心观点、主要争议、已形成共识、未解决分歧、关键风险、证据与信息缺口、可选方案及优缺点、议长建议、建议可信程度及依据、推测 / 待验证标注、来源说明。解析器会程序化移除「全体一致」这类在有反对意见时的伪造共识，并补齐分歧。
- **真实状态与动画绑定**：`draft → preparing → independent → crossExam → followUp → summarizing → completed / failed / cancelled`；议员像素状态由真实立场与文本驱动（thinking / speaking / agreeing / disagreeing / warning），不随机播放。
- **失败如实记录**：网络错误 / 401 / 403 / 429 / 超时 / 无效响应 / 5xx / 预算超限统一分类；仅网络、超时、限流、服务端错误做有限自动重试；失败会议标记「议事未完成」、保留已产生发言、**不伪造议长总结**，可重试或取消。
- **完整持久化**：议题、模式、参与议员、各轮发言、议长报告、模型 / 供应商信息（仅非敏感字段）、调用次数与 Token、用户裁定、会议时间全部落盘；`storageKey` 保持 `mind_council.state.v1`，`schemaVersion` 升到 2，v0.1.0 数据无损升级。

### v0.2.1 新增：表决可读性（本次唯一目标）
- **结构化表决协议**：每位议员的表决拆成 `vote` / `position` / `reason` / `reservation` / `confidence` / `missing_info` / `detailed_reasoning`。`vote` 是六种正式立场之一：赞成、有条件赞成、弃权、有条件反对、反对、暂无法判断。
- **表决卡**：第一行头像 + 姓名 + 专业，右侧立场标签；第二行一句话立场说明 + 信心；第三行核心理由（最多两行）。有保留意见才显示保留行，`uncertain` 才显示「还缺什么信息」。
- **完整论证默认折叠**：点「展开完整论证」才显示完整理由、详细分析与原始模型响应，再点收起。默认视图不会出现 600 字大卡。
- **完整论证也不许注水**：`detailed_reasoning` 限 150～260 字、最多 3 段、第一人称；交叉质疑 / 回应阶段限 200～350 字。要求说人话（「我担心的是…」「除非…否则…」），不要小标题、不要模板腔排比。
- **议长只认 `vote` 字段**：议长总结直接读结构化投票，不从摘要文字猜立场；报告新增「议长依据的正式表决结果」，逐条列出谁投了什么、立场说明是什么。解析器会拒绝把「有条件赞成」写成「赞成」。
- **旧记录照常打开**：没有 `votes` 字段的老会议、以及模拟会议，走 `LegacyVoteCard` 兼容卡——立场沿用原记录标注，点开看原文，不改写、不推断。
- **不重复占屏**：独立观点已在表决区紧凑显示，议事记录区不再重复铺一遍全文，只留质疑、回应与补充分析。

---

## 4. 明确区分（交付清单）

### ✅ 已实现
第 3 节全部页面与闭环；v0.2.0 的真实模型网关、密钥安全存储、连接测试、议员独立提示词、动态调度器、事件流执行器、结构化议长报告、失败 / 重试 / 取消、双引擎标识；v0.2.1 的结构化表决协议、紧凑表决卡、完整论证折叠与收起、议长引用真实投票、新旧记录兼容、议事记录去重、提示词字数与口语化约束。

### ✅ 已测试通过（本机）
`flutter analyze` 0 issues；`flutter test` **65/65 通过**（v0.2.1 当时的口径；当前为 215/215，见 §16.5）；debug / release APK 构建成功；包名版本、权限、签名、随包素材、SHA-256 全部核验。详见第 5 节。

### ❌ 未实现（本版本）
真实外部事实核查 / 联网检索、多模型供应商并行路由与计费、真实长期向量记忆、主动提案的事件源、云端同步 / 账号体系、正式发布 keystore、adaptive icon、自动付款 / 消息 / 日历 / 天气 / 票务集成、复杂逐帧动画、多语言。

### 🟡 仅有 UI 占位 / 待配置验收
- **真实模型的实网连接测试**：本机没有可用的 API Base URL / Key / Model，因此**没有对真实模型服务发起过连接测试或真实议事**；代码路径已由 Mock HTTP 覆盖，保留为「待配置验收项」，**不标记为 PASS**。
- **v0.2.1 表决卡在真实模型下的字数表现**：Mock 响应是短文本，无法证明真实模型一定守住 150～260 字。需要你在配置真实模型后抽看几场会，确认折叠前后的实际长度与语气；**本轮不标 PASS**。
- 议员「记忆摘要」中的种子摘要（历史发言仍聚合本机真实会议记录）。
- 提案的「可信程度」数值（模拟标注，不是统计概率）。
- 临时专家与委员会详情展示（结构已建模，本版只读）。

### 🔌 需要真实 API 配置 / 后端支持
真实 API Key 配置、供应商可用性、模型输出质量与费用控制、真实多轮议事体验、外部证据检索、长期记忆、跨设备同步。

---

## 5. 测试记录（自动化测试报告）

### 环境

| 项目 | 值 |
|---|---|
| Flutter / Dart | 3.47.9 stable / 3.13.7 |
| JDK | 25.0.4.1（`D:/jdk`） |
| Android SDK | `D:/dev/android-sdk`（platform-tools、platforms 34/35/36、build-tools 35/36、CMake 3.22.1） |
| Gradle | 9.3.1（华为云镜像预置发行包；用户级代理端口 `7897`） |
| 命令 | `flutter analyze` / `flutter test` / `flutter build apk --debug` / `flutter build apk --release` |

> 运行 `flutter test` 前需清除 `HTTP_PROXY` / `HTTPS_PROXY` / `http_proxy` / `https_proxy`：本机代理会拦截 `flutter_tester` 的 localhost WebSocket。Gradle 依赖下载则依赖用户级 `~/.gradle/gradle.properties` 的 `systemProp.*` 代理。

### 结果

| # | 检查项 | 命令 / 方式 | 结果 |
|---|---|---|---|
| 1 | 静态分析 | `flutter analyze` | ✅ PASS — `No issues found! (ran in 14.1s)` |
| 2 | 完整测试套件 | `flutter test` | ✅ PASS — `+65: All tests passed!`（v0.1.0 30 + v0.2.0 20 + v0.2.1 15） |
| 3 | v0.1.0 模型 / 辩论 / 持久化 / Widget 测试 | 4 个既有测试文件 | ✅ PASS — 30/30，v0.2.1 未破坏任何旧行为 |
| 4 | v0.2.0 Mock HTTP 测试 | `test/real_ai_test.dart` | ✅ PASS — 20/20，`package:http/testing.dart` + 内存安全存储，**不依赖真实 API Key、不发外部请求** |
| 5 | v0.2.1 表决专项测试 | `test/vote_readability_test.dart` | ✅ PASS — 15/15，覆盖六种立场、短理由、空保留意见、折叠展开、超长兜底、格式错误、旧记录兼容、议长引用真实投票、多议员纵向可读性 |
| 6 | Android debug APK | `flutter build apk --debug` | ✅ PASS — `app-debug.apk`，182,773,756 字节，27.8s |
| 7 | Android release APK | `flutter build apk --release` | ✅ PASS — `app-release.apk`，54,463,592 字节（51.9MB），28.3s |
| 8 | APK 元信息 | `aapt2 dump badging` | ✅ PASS — `com.mindcouncil.mind_council`、`versionName 0.2.1` / `versionCode 3`、`minSdk 24` / `targetSdk 36`、应用名「主脑议会」、3 个 ABI |
| 9 | APK 权限 | `aapt2 dump badging` | ✅ PASS — `INTERNET` + AndroidX 自动的 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`；未申请位置 / 通讯录 / 存储等其它权限 |
| 10 | APK 签名 | `apksigner verify --verbose` | ✅ PASS — `Verifies`，v2 签名有效，1 个签名者 |
| 11 | 角色资源与图标 | APK zip 内容 + `aapt2` badging | ✅ PASS — 56 张 mindlings PNG + 1 个 `manifest.json`；5 档原创桌面图标均在包内 |
| 12 | 旧交付包未被覆盖 | `sha256sum` 前后对比 | ✅ PASS — v0.1.0 仍为 `0573dfa1…5f0bf2cac`（52,445,476 B）；v0.2.0 仍为 `b5a979f8…24ae3357`（54,217,804 B） |
| 13 | 深色主题 / 视觉 | 代码审查 + 生成素材人工查看 | 🟡 已实现并人工检查，**未做像素级自动化截图对比** |
| 14 | 真实 API 连接测试 | 需用户提供配置 | ⬜ **未执行** — 无 API Key / Base URL，Mock HTTP 已覆盖代码路径，不算 PASS |
| 15 | 实体设备安装与运行 | `adb devices` | ⬜ **未执行** — `adb devices` 为空，无 AVD，无法做真机验收 |

### v0.2.0 任务书 15 项验收点与测试对应

| # | 验收点 | 覆盖测试（`test/real_ai_test.dart`） |
|---|---|---|
| 1 | 配置保存读取 | #1 配置保存与读取 |
| 2 | API Key 安全存储 | #2 密钥隔离、#3 删除配置 |
| 3 | 连接测试成功 / 失败 | #4 真正请求模型、#5 401 失败分类 |
| 4 | 模型响应解析 | #6 文本 / usage / model / attempts |
| 5 | 超时和 429 处理 | #8 超时分类、429 有限重试成功与失败；#7 401/403 不重试 |
| 6 | 不同议员提示词隔离 | #9 系统提示词互不相同、含四个可编辑人格维度 |
| 7 | 独立分析阶段互不可见 | #10 提示词级 + #12 真实运行请求级双重验证 |
| 8 | 动态参与者选择 | #11 简单 / 标准 / 复杂的人数、轮数、专家、委员会、预算 |
| 9 | 交叉质疑和回应 | #12 质疑带目标、#13 复杂议题回应与专家补充 |
| 10 | 议长总结结构 | #14 报告解析 / 反伪造共识 / 待验证标注；#13 字段完整性 |
| 11 | 会议记录持久化 | #17 模型信息、发言、报告、裁定落盘且不含密钥 |
| 12 | 重启恢复 | #18 会议、报告、裁定、引擎模式完整恢复 |
| 13 | 模拟 / 真实模式标识 | #19 默认模拟零请求、显式切换才真实调用、标识持久化 |
| 14 | 模型失败状态恢复 | #15 失败不伪造总结 + 重试恢复；#16 取消状态 |
| 15 | 用户最终裁定不受 AI 结果覆盖 | #20 裁定后 AI 事件不改写会议、不可被重试覆盖 |

### v0.2.1 任务书 9 项验收点与测试对应

| # | 验收点 | 覆盖测试（`test/vote_readability_test.dart`） |
|---|---|---|
| 1 | 六种表决立场 | 六种立场全部可解析；别名 / 大小写 / 连字符 / 中文标签容错；未知值不猜测 |
| 2 | 简短理由解析 | 短字段分层保存，`reason` / `position` / `confidence` 各自独立，原文不裁剪 |
| 3 | 保留意见为空 | 缺字段与空白字符串都不编造，UI 不出现保留行 |
| 4 | 完整论证展开 / 收起 | Widget 测试点击 `vote_expand_toggle` 两次，验证文案与内容切换 |
| 5 | 超长理由兜底 | 600 字理由只在展示层截断到 80 字，存储与完整论证不变 |
| 6 | 模型输出格式错误 | 纯文本、缺 `vote`、非法值、截断 JSON、空串一律兜底且保留原文；代码块与前缀文字仍能提取 |
| 7 | 旧版历史记录兼容 | 删除 `votes` / `chairReport` / `runStatus` 等字段后仍可读；`storageKey` 与 `schemaVersion` 未变；旧式发言走 `LegacyVoteCard` |
| 8 | 议长总结引用投票结果 | 报告 `voteReferences` 与真实 `vote` 一致；发言全标「支持」但投票有反对时，仍判定有分歧并降级伪造共识；提示词注入正式表决结果 |
| 9 | 多位议员表决纵向可读性 | 6 张表决卡同屏，立场标签唯一、全部默认折叠、单卡高度 < 280px |

### 未通过 / 未执行 / 已修复的失败

- **未执行**：真实 API 实网连接与真实模型议事、真机安装与交互、重启后档案真机复查、性能 / 内存 / 耗电、多语言与无障碍测试。**均不标记为 PASS**。
- **已修复 1**（v0.1.0）：`flutter test` 的 `WebSocketException: Invalid WebSocket upgrade request` → 清除 shell 代理变量。
- **已修复 2**（v0.1.0）：Gradle wrapper 下载超时 → 华为云镜像预置；Kotlin 增量缓存 `different roots` → `PUB_CACHE` 迁到 D 盘 + `kotlin.incremental=false`。
- **已修复 3**（v0.2.0）：`ai_config_page.dart` 未使用 import → `flutter analyze` 从 1 issue 修到 0 issues；服务层 `num → int` 类型问题、Controller 的 `testConnection` 调用对象、`onDone` 异步收尾、`switch` fallthrough、`AgendaItem.done` 可变性均已在集成阶段修正。
- **已修复 4**（v0.2.0）：旧 Widget 测试在首页新增引擎入口卡片后找不到首屏外的「需要你处理」→ 改为分段滚动后断言，当时的 50 项测试全部通过。
- **已修复 5**（v0.2.0）：release 包原本没有 `INTERNET` 权限，真实模型调用必然失败 → 在 `main/AndroidManifest.xml` 补充该权限并核验。
- **已修复 6**（v0.2.0）：首次构建报 `Connect to 127.0.0.1:11337 … Connection refused`，AGP 8.5.1 无法解析 → 本机代理端口已变为 7897，更新用户级 Gradle 代理配置并重启 daemon 后构建通过。
- **已修复 7**（v0.2.1）：`voteStanceFromId` 归一化时只去空格和连字符、没去下划线，导致协议 id 自己（`conditional_support`）都解析失败，议长引用回退成「暂无法判断」→ 正则改为 `[\s\-_]` 并补断言。
- **已修复 8**（v0.2.1）：表决卡与真实会议状态块里的 `ExpansionTile` 放在带底色的 `Container` 内，Flutter 3.47 断言「ListTile 的 ink splashes 会被 DecoratedBox 遮挡」→ 给 `ListTile` 加透明 `Material` 祖先。
- **已修复 9**（v0.2.1）：旧记录集成测试里 `find.text('反对')` 同时命中页面上的立场选择器 → 改为在 `LegacyVoteCard` 子树内断言。
- **已修复 10**（v0.2.1，按你的要求追加）：提示词原本写 `detailed_reasoning`「长度不限」，模型很容易再写 600 字 → 收紧到 150～260 字、最多 3 段、第一人称口语化，并补测试断言。
- **环境提示**：`flutter doctor` 的 Windows Version / Visual Studio / Chrome / Connected device 检查在本沙箱内不可用，与 Android APK 构建无关。

---

## 6. 已知问题与后续建议

1. **真实 API 未配置**：本机没有可用的模型服务，连接测试、真实议事、以及 v0.2.1 新提示词的实际字数表现都还没在实网验证；配置后需要补测。
2. **模型输出质量取决于供应商**：原型只做结构约束与程序化校正（禁止伪造共识、标注待验证），不能替代外部事实核查；议长报告中的「可信程度」是模型自述，不是统计置信度。
3. **网络权限是必要的**：`INTERNET` 会随包声明；即使保持模拟模式不发请求，权限本身仍存在。若只想用离线版本，可安装保留的 v0.1.0 APK。
4. **release 签名**：仍使用 Flutter 默认 debug keystore，便于安装体验；正式发布需配置正式 keystore 并启用 v3 签名。
5. **单键整存**：会议数量大后建议迁移到 `drift` / `Isar` 并做分页；当前 `storageKey` 保持不变以确保 v0.1.0 数据兼容。
6. **未做云端同步与备份**：卸载 App 会清除本机数据（包括会议记录，但 API Key 存于系统安全存储，同样随卸载清除）。
7. **未做真机验收**：本机无 Android 真机 / 模拟器；安装后的真实交互、像素角色渲染、重启复查需在设备上补测。
8. **构建环境依赖**：首次构建需 Gradle 发行包与 Maven 依赖（v0.2.0 新增 `flutter_secure_storage` 触发 AGP 8.5.1 与 SDK Platform 34 下载）；换机器需按第 1、5 节重新配置镜像与代理。
9. **桌面图标为 legacy PNG**、**Fat APK**（三套 ABI，约 52MB）：正式发布可加 adaptive icon 并用 `--split-per-abi` 减小体积。
10. **建议**：后续接入外部检索 / 事实核查服务、多供应商路由与按议员分配模型、Token 成本可视化、会议导出（导出前再次确认不含密钥）。

> **v0.2.1 补充**：150～260 字（表决）与 200～350 字（质疑回应）都是提示词级生成目标，模型不一定百分之百服从。超长不会丢内容——默认视图截到两行并提示「理由较长」，展开仍能看到全文；嫌某位议员啰嗦，可以在「议员」页调它的发言风格，或换一个更听指令的模型。

---

## 7. 原型视觉设计说明

- **基调**：深海蓝黑 `#0B1118` + 石墨表面 `#121B24`；主强调色薄荷青 `#6FD6C0`，辅以琥珀（待处理 / 分歧）、紫（议长 / 主脑）、珊瑚红（反对）。不使用大面积渐变、玻璃拟态或游戏 HUD。
- **层级**：靠字号 / 字重 / 留白 / 细分隔线组织；只有欢迎区、议长总结、最终建议等少数语义区块使用容器。
- **排版**：中文系统字体，标题 19–25、正文 12.5–14、辅助 10.5–11.5，行高 1.55–1.7。
- **底部导航**：Material 3 `NavigationBar` 五个固定模块，`IndexedStack` 保留各页滚动位置与筛选状态。
- **v0.2.0 议会页重点**：阶段指示、正在思考的议员、独立观点、交叉质疑关系、议员回应、议长总结、最终裁定入口分区呈现；状态动画与真实议事事件绑定，不随机播放；真实 / 模拟标识常驻可见。
- **v0.2.1 表决卡**：字段位置固定——头像 / 姓名 / 专业、立场标签 + 信心、一句话理由、可选保留意见、可选「仍缺」；6 张卡竖排可以直接横向扫读。颜色沿用既有语义：赞成绿、有条件赞成青、弃权灰、有条件反对琥珀、反对珊瑚、暂无法判断紫。完整论证折在按钮后面，点开才出现，视觉上不抢立场。
- **原创角色 IP「Mindlings」**：8 个角色各有独特外轮廓（菱形能量体、几何晶体、四角星、三瓣体、电路芯片、楔形单眼、双瓣体、中性八边形）；7 种状态 Idle / Thinking / Speaking / Agreeing / Disagreeing / Warning / Sleeping 通过眼形、嘴形与附加像素区分。56 张 128×128 PNG（16×16 网格 ×8 最近邻放大）由 `tooling/generate_mindlings.py` 纯标准库生成，**随包离线可用**。
- **Android 桌面图标**：`tooling/generate_launcher_icon.py` 复用主脑核心 idle 形象，输出 48 / 72 / 96 / 144 / 192 五档 PNG。

---

## 8. 模拟数据说明

- **三个完整案例**（`lib/data/mock_scripts.dart`）：购买设备类「我应该购买哪台电脑？」、学习规划类「如何安排下个月的学习计划？」、生活决策类「我应该去哪里旅行？」，每个含 4 条议程、6 条独立分析、4 条交叉质疑、3 条补充质询（含 1 位临时专家）、议长总结、3 条保留意见、条件式建议。
- **通用流程**：任意议题按「目标 / 约束 / 信息缺口 / 条件式建议」生成，明确写出「本地脚本、未调用真实模型、未获取外部数据」。
- **种子示例会议**：首次启动生成 3 场会议（1 场已裁定、2 场待裁定），分别演示三种模式与不同复杂度。
- **与真实 AI 共存**：模拟数据完全保留，切换真实引擎不会改写任何历史会议、裁定或议员资料；两类会议用 `isSimulated` 与 `cautions` 明确区分，档案中可同时查看。

---

## 9. 模型配置使用说明与架构变更（v0.2.0 → v0.2.1）

### 9.1 如何使用真实 AI

1. 首页「议事引擎」卡片或议会页右上角进入**模型配置**。
2. 填写 **API Base URL**（任意 OpenAI-compatible 地址，如 `https://your-host/v1`；程序自动补全 `/chat/completions`）、**API Key**、**Model**、供应商标签、超时秒数（5–180）。不写死任何供应商。
3. 点**连接测试**：会真正向该模型发一次请求，成功显示回显与模型名，失败显示安全错误分类（未配置 / 网络 / 401 / 403 / 429 / 超时 / 无效响应 / 服务端 / 预算 / 已取消 / 未知）。
4. 保存配置后，在首页把引擎从「模拟议事」切到「真实 AI 议事」。默认保持模拟，避免误调用。
5. 创建议题后，会议详情页会显示实时阶段、正在思考的议员、模型用量与调度依据；失败可**重新议事**或**取消**。
6. 删除配置会同时删除安全存储中的密钥，并把引擎安全回退到模拟模式。

> **数据边界**：真实模式下只会把**议题文本与已产生的议事发言**发送给你自己配置的模型服务；不会读取其它 App 的私人数据，不会自动采集生活数据。配置页对此有明确披露。API Key 只进入 Android `EncryptedSharedPreferences`（由 Keystore 保护），不写入普通 JSON、会议记录、日志或导出内容；会议记录只保存非敏感的供应商标签、模型名、Base URL 主机名、调用次数与 Token 数。

### 9.2 架构变更（v0.1.0 → v0.2.0）

| 层 | v0.1.0 | v0.2.0 增量 |
|---|---|---|
| 依赖倒置 | `interfaces.dart` 5 个抽象接口 + 5 个 Mock 实现 | 接口契约不变；Mock 实现保持为默认路径，新增真实实现与注入点 |
| 模型网关 | `MockModelProvider.complete()` 抛 `UnimplementedError`，`isRealAi=false` | 新增 `OpenAiCompatibleModelProvider.chat()` / `testConnection()`，`isRealAi=true`，统一封装 HTTP；Widget 不直接调用 API |
| 配置与安全 | 无 | 新增 `AiConfigService` + `SecureKeyValueStore`（`FlutterSecureKeyValueStore` / `InMemorySecureStore`）；非敏感配置存独立 `shared_preferences` 键，密钥存安全存储 |
| 提示词 | 无 | 新增 `PersonaPrompts`：每位议员独立系统提示词；独立 / 质疑 / 回应 / 专家 / 议长分阶段提示词 |
| 调度 | `MockCouncilOrchestrator` 按脚本复杂度 | 新增 `RealCouncilOrchestrator.plan()`：领域打分、风险识别、参与者上限、轮数、专家 / 委员会、预算与调度依据 |
| 执行 | `MockDeliberationService.createSession()` 一次性生成 | 新增 `RealDeliberationService.run()` 返回 `Stream<DeliberationEvent>`；Controller 逐事件落盘，中途失败保留已产生发言 |
| 议长总结 | 脚本字符串 | 新增 `ChairReport` + `ChairReportParser`：严格 JSON、程序化反伪造共识、补齐分歧、标注待验证 |
| 状态机 | `SessionStatus` 三态 | 新增 `SessionRunStatus` 九态（含 failed / cancelled）驱动 UI 与动画 |
| 持久化 | `AppState` 单键 JSON，`schemaVersion 1` | `schemaVersion 2`、`storageKey` 不变；新增 `engineMode`、`runStatus`、`aiMeta`、`chairReport`、`failureNote`、`planReasons`；旧 JSON 缺字段时 `runStatus` 回退为 `completed` |
| 预算与容错 | 无 | `_RunGuard` 限制调用次数 / Token / 总时长；仅可重试错误有限自动重试；失败绝不伪装成功 |
| Android | release 无 `INTERNET` | main manifest 补 `INTERNET`；新增插件触发 AGP 8.5.1 与 SDK Platform 34 |

### 9.3 关键服务清单

| 文件 | 职责 |
|---|---|
| `services/secure_store.dart` | 敏感值存储抽象；Android 使用 `encryptedSharedPreferences: true` |
| `services/ai_config_service.dart` | 配置读写、Base URL 归一化、密钥与配置分离、删除 |
| `services/openai_model_provider.dart` | `chat/completions` 请求、响应解析、错误分类、有限重试、真实连接测试 |
| `services/persona_prompts.dart` | 议员人格提示词、阶段提示词、立场识别与视觉状态映射 |
| `services/real_council_orchestrator.dart` | 复杂度 / 领域 / 风险判定，参与者、轮数、专家、委员会、预算 |
| `services/real_deliberation_service.dart` | 事件流议事执行、预算守卫、失败与取消语义 |
| `services/chair_report_parser.dart` | 结构化报告解析与反伪造校正 |
| `services/council_controller.dart` | 双引擎切换、事件订阅、逐事件落盘、重试 / 取消、用户裁定守卫 |
| `features/settings/ai_config_page.dart` | 配置界面与连接测试交互 |

> 五个 v0.1.0 抽象接口仍保留，未来可继续替换为多供应商路由、向量记忆或事件驱动的提案引擎，**UI 无需重写**。

---

## 10. 本地持久化说明

`StorageService` 把整份 `AppState` 序列化为单个 JSON 写入 `shared_preferences`（键 `mind_council.state.v1`，**v0.2.0 未改键名**，`schemaVersion` 由 1 升为 2）。选择单键整存：原型数据量小，避免「会议已写入但裁定未写入」的不一致。

保存内容：当前交互模式、议事引擎模式、议员资料（含改名 / 暂停 / 人格维度）、议题与会议记录（含真实议事的阶段、发言、结构化表决、议长报告、模型来源信息、用户裁定）、提案及状态、档案决议。

> v0.2.1 的 `votes` 是可选字段：新记录会写进去，旧记录读出来是空列表，UI 自动走兼容卡。没做版本迁移，`schemaVersion` 仍是 2。

**另行存放**：非敏感模型配置 → `mind_council.ai_config.v2`（shared_preferences）；API Key → `mind_council.api_key.v2`（Android 安全存储）。两者都不进入 `AppState` 的单键 JSON。

验证点：App 重启后数据仍在；模拟 / 真实两类会议可同时归档；修改议员后仍在；裁定可修改且不重复生成决议；配置删除不会残留密钥；解析失败时安全回退到重新播种。

---

## 11. 权力边界（产品基线，未改动）

议会只提供建议，用户始终拥有最终决定权。禁止：自动付款、自动发送消息、擅自执行现实操作、未经授权访问其它 App 私人数据、把 AI 立场描述为客观事实、把建议变成不可撤销的决定。原型中「接受建议」仅代表用户认可，不代表系统执行；裁定可随时修改。

v0.2.0 补充：AI 议员的立场是模型生成的观点，**不构成统计意义上的投票结果**；议长建议的可信程度是模型自述，不是事实核查结论；真实模式下用户明确知晓议题文本会发送给自己配置的模型服务；本版本不自动采集生活数据。

v0.2.1 补充：表决卡里的「赞成 / 反对」是议员观点，不是你的投票，也不是统计结果；议长报告引用的 `vote` 只是让立场可核对，不改变「用户最终决定」这条边界。

---

## 12. 自主设计决策记录

| 决策 | 理由 |
|---|---|
| 只引入 `shared_preferences` 一个外部依赖（v0.1.0） | 避免为原型引入状态管理 / 路由 / 代码生成等复杂度 |
| v0.2.0 只新增 `http` + `flutter_secure_storage` | 真实模型调用 + Android 安全存储的最小必要依赖，不引入大型框架 |
| 手写 `toJson/fromJson` | 不引入 `build_runner`，模型可读、构建更快 |
| 单键整存 JSON | 数据规模小，一致性最简单可靠 |
| 保持 `storageKey` 不变、`schemaVersion` 升 2 | v0.1.0 用户升级后历史会议 / 裁定 / 议员资料无损恢复 |
| 默认模拟、显式切换真实 AI | 避免误触发网络请求与费用；模拟会议零请求可验证 |
| API Key 与普通 JSON 严格分离 | 密钥不进入会议记录 / 日志 / 导出内容；异常文案也只含安全分类 |
| `RealDeliberationService` 用事件流而非一次性返回 | 中途失败也能保留已产生发言，并可如实标记「未完成」 |
| 议长报告用严格 JSON + 程序化校正 | 不依赖模型自我报告「是否达成共识」，有反对意见时自动降级伪造共识 |
| 独立分析阶段不传他人发言 | 保证立场差异来自议员人格与议题，而不是互相抄答案 |
| 预算守卫 + 有限重试 | 防止失控调用；失败不能伪装成功 |
| 用户裁定后丢弃后续 AI 事件 | 最终决定权属于用户，AI 结果不得覆盖已裁定会议 |
| 像素角色程序化生成 PNG | 满足本地素材随包、离线可用、可复现 |
| 应用名改中文、原创桌面图标 | Flutter 模板默认资源不像成品 |
| release 包补 `INTERNET` 权限 | 真实模型调用的必要条件；v0.1.0 离线 APK 仍保留，用户可自行选择 |
| 不覆盖 v0.1.0 APK，新文件名 `…v0.2.0.apk` | 保留可回退的离线版本，符合「不删除用户已有文件」 |
| 用 `aapt2` / `apksigner` / zip 内容校验 APK | 无真机时，用可验证的静态证据替代「看起来装好了」 |
| v0.2.1：短字段 + `detailed_reasoning` 放同一次调用 | 既拿到能扫读的立场，又保留完整论证，不额外增加模型调用次数和费用 |
| v0.2.1：解析器只认 `vote` 字段 | 不把「有条件赞成」误读成「赞成」，议长引用的是真投票，不是文字猜测 |
| v0.2.1：`schemaVersion` 仍为 2、不做迁移 | `votes` 是可选用字段，旧记录读成空列表即可，没必要为一个字段重写存储层 |
| v0.2.1：议事记录区过滤已展示的独立观点 | 否则表决卡和 600 字发言卡会把同一内容铺两遍，页面照样长 |
| v0.2.1：字数写进提示词而不是硬截断 | 硬截断会丢风险信息；让模型自己收敛，超长只在 UI 层兜底 |
| v0.2.1：给 `ExpansionTile` 加透明 `Material` | 卡片有底色时 Flutter 会断言 ink splashes 被遮挡，加一层 Material 最干净 |

---

## 13. 版本与交付物（v0.2.1 历史记录）

> 本节是 **v0.2.1 当时的交付记录**，保留原貌以便追溯。**当前版本 v0.5.1 的默认下载入口见文首，v0.5.0 两份 APK 的区分与哈希见 §0.1**，不要拿本节的数字去核对现在的安装包。

`0.2.1+3` — 第三版：v0.2.0 的真实 AI 议事 + 表决可读性优化。

| 交付物 | 文件 / 内容 |
|---|---|
| v0.2.1 最终安装包 | `MindCouncil-Android-Prototype-v0.2.1.apk`（54,463,592 字节，v2 签名） |
| v0.2.1 SHA-256 | `c7f126ce6e1b1b341406bf556b501414234e023a89bb76ee8c1b2b2298618bc7` |
| Debug 包 | `build/app/outputs/flutter-apk/app-debug.apk`（182,773,756 字节） |
| Release 包 | `build/app/outputs/flutter-apk/app-release.apk`（54,463,592 字节） |
| v0.2.0 包（保留） | `MindCouncil-Android-Prototype-v0.2.0.apk`（54,217,804 字节，SHA-256 `b5a979f8…24ae3357`） |
| v0.1.0 离线包（保留） | `MindCouncil-Android-Prototype-v0.1.0.apk`（52,445,476 字节，SHA-256 `0573dfa1…5f0bf2cac`） |
| 源码 | `lib/` 59 个 Dart 文件（约 12,311 行）+ `test/` 6 组 65 项（约 2,463 行）+ `assets/mindlings/` 56 PNG + `tooling/` + `android/` |
| 文档 | 本 README（表决协议、兼容结果、修改文件清单、测试报告、完成 / 未完成 / 已知问题、实机验收情况） |
| 真实 API 验收 | **待配置** — 本机无可用配置，未对真实模型服务发起请求 |
| 实机验收 | **未执行** — `adb devices` 为空、无 AVD |

---

## 14. v0.2.1 表决协议、兼容性与修改文件

### 14.1 表决协议

模型在一次调用里输出一个 JSON 对象：

```json
{
  "vote": "support | conditional_support | abstain | conditional_opposition | oppose | uncertain",
  "position": "不超过 20 字的立场说明",
  "reason": "30～60 字，只写最重要的一条理由",
  "reservation": "20～40 字的保留意见，可以为空",
  "confidence": "高 / 中 / 低",
  "missing_info": "仅 uncertain 时必填",
  "detailed_reasoning": "150～260 字的口语化论证，最多 3 段"
}
```

硬规则：

- `vote` 只能来自这个字段。解析器不会从 `position` / `reason` / `detailed_reasoning` 的文字里推断立场。
- 解析失败（没 JSON、缺 `vote`、非法值、截断）→ `parsed=false`、`vote=null`，原文完整留在 `rawResponse`，UI 显示「未形成结构化表决」并可展开全文。
- 解析阶段不裁剪任何文本；80 字 / 20 字只是 UI 默认展示上限，完整内容一定可展开。
- 同一次调用里先「详细分析」再「最终表决」，所以不增加模型调用次数和 Token 预算。

### 14.2 新旧记录兼容结果

| 场景 | 读取结果 | UI 表现 |
|---|---|---|
| v0.2.1 新会议（有 `votes`） | `votes` 正常反序列化 | `VoteCard` 紧凑卡 + 议长报告引用投票 |
| v0.2.0 真实 AI 会议（无 `votes`） | `votes` 为空列表，其余字段照旧 | `LegacyVoteCard`，立场沿用 `Speech.stance` |
| v0.1.0 模拟会议（无 `votes`） | 同上，`runStatus` 回退 `completed` | 同上 |
| 某位议员解析失败 | 该条 `parsed=false`、`vote=null` | 显示「未形成结构化表决」，展开看原文 |
| 旧议长报告（无 `voteReferences`） | 空列表 | 报告里显示「旧式报告没有结构化表决字段」 |

`storageKey` 仍是 `mind_council.state.v1`，`schemaVersion` 仍是 2。没有数据迁移，也没有改写任何历史文本。

### 14.3 本次修改文件

**新增**

- `lib/models/vote_record.dart`
- `lib/services/vote_record_parser.dart`
- `lib/widgets/vote_card.dart`
- `test/vote_readability_test.dart`

**修改**

- `lib/models/ai_deliberation.dart` — `ChairReport.voteReferences`、`DeliberationEvent.vote`、`vote` 事件类型
- `lib/models/council_session.dart` — `votes` 字段与序列化
- `lib/services/persona_prompts.dart` — 表决 JSON 协议、字数与口语化约束、议长引用投票
- `lib/services/real_deliberation_service.dart` — 表决解析、`vote` 事件、议长注入
- `lib/services/chair_report_parser.dart` — 按结构化投票判断分歧、生成 `voteReferences`
- `lib/services/council_controller.dart` — 接收 `vote` 事件落盘、重试时清空
- `lib/features/council/session_detail_page.dart` — 表决区、议事记录去重、议长报告引用、`Material` 修复
- `lib/core/constants.dart` — 版本 `0.2.1`
- `pubspec.yaml` — `0.2.1+3`
- `README.md`

**没有动**

`openai_model_provider.dart`（模型网关）、`real_council_orchestrator.dart`（调度器）、三种交互模式、API 配置与安全存储、v0.1.0 模拟议事路径。

---

## 15. v0.3.0：GitHub 正式发行体系与 Android 应用内更新器

### 15.1 仓库分工（源码不公开）

| 仓库 | 可见性 | 放什么 | 谁访问 |
|---|---|---|---|
| `DrFUT/MindCouncil` | **私有** | 完整源码、测试、文档、CI / Release 工作流 | 你 |
| `DrFUT/MindCouncil-Releases` | 公开 | `release-notes.md`、`update-manifest*.json`、`SHA256SUMS.txt`、`MindCouncil-vX.Y.Z.apk` | App 匿名只读 |

源码仓库**没有**也**不会被**设为 Public。发行仓库的 Tag 打在发行仓库自己的提交上，GitHub 自动生成的源码归档只包含那几个元数据文件，不会泄露私有源码。

**v0.5.1 正式发行入口（默认下载入口）**：[Release v0.5.1](https://github.com/DrFUT/MindCouncil-Releases/releases/tag/v0.5.1) ｜ [APK 直链](https://github.com/DrFUT/MindCouncil-Releases/releases/download/v0.5.1/MindCouncil-v0.5.1.apk) ｜ [发行仓库](https://github.com/DrFUT/MindCouncil-Releases)。最终体积与 SHA-256 见该 Release 页的 `SHA256SUMS.txt` / `update-manifest.json`。

**v0.5.0 正式发行入口（2026-11-11 发布，历史版本）**：[Release v0.5.0](https://github.com/DrFUT/MindCouncil-Releases/releases/tag/v0.5.0) ｜ [APK 直链](https://github.com/DrFUT/MindCouncil-Releases/releases/download/v0.5.0/MindCouncil-v0.5.0.apk)。文件信息、哈希与验收记录见 §0.1 和 `docs/migration/evidence/v0.5.0-release-20261111/`。

### 15.2 更新器实现清单

**新增**

- `lib/core/update_config.dart` — 发行仓库、清单/附件地址白名单、体积上限、超时、自动检查间隔、固定证书指纹位
- `lib/models/update_manifest.dart` — 清单强类型 + 24 个校验问题码（逐字段、不只在第一条失败时退出）
- `lib/services/apk_bridge.dart` — 原生能力抽象（`ApkBridge`）+ MethodChannel 实现 + 安装事件模型
- `lib/services/update_service.dart` — 检查 / 下载 / 五层校验 / 失败分类（`UpdateFailureCode` 19 种）
- `lib/services/update_preferences.dart` — 自动检查开关、上次检查时间、清单缓存、12 小时频率限制
- `lib/features/settings/update_page.dart` — 软件更新页（版本、检查、更新日志、进度、取消、重试、自动检查开关）
- `lib/features/settings/about_page.dart` — 关于主脑议会（版本、更新入口、模型配置、数据边界、发行渠道）
- `docs/UPDATER.md` — 清单协议、校验链、安装桥、测试覆盖表
- `test/update_manifest_test.dart`（23）/ `test/update_service_test.dart`（25）/ `test/update_ui_test.dart`（16，含启动检查 4 项）

**修改**

- `android/app/src/main/kotlin/com/mindcouncil/mind_council/MainActivity.kt` — 从空壳改为更新器原生桥
- `android/app/src/main/AndroidManifest.xml` — 增加 `REQUEST_INSTALL_PACKAGES`
- `lib/features/archive/archive_page.dart` — 底部「关于」入口
- `lib/app/navigation.dart` — `openAbout` / `openUpdate`
- `lib/core/constants.dart` — 版本 `0.3.0`（`schemaVersion` 仍为 2，会议数据结构未变）
- `pubspec.yaml` — `0.3.0+4`，新增 `crypto`（流式 SHA-256）
- `android/app/build.gradle.kts` — 签名改为 `key.properties` 驱动，缺文件回退 debug
- `.github/workflows/ci.yml` / `.github/workflows/release.yml` — 分析与测试 / 构建签名发布
- `test/widget_test.dart` — 增加「档案 → 关于主脑议会」路径测试
- `test/vote_readability_test.dart` — 版本断言随 v0.3.0 更新（兼容红线仍是 storageKey + schemaVersion）

**没有动**：模型网关、调度器、三种交互模式、表决协议与表决卡、API 配置与安全存储、会议记录存储键。

### 15.3 校验链（一句话版）

清单字段 → 下载体积 → SHA-256 → APK 包名与 versionCode → APK 签名证书 == 清单 == 本机已装证书。任何一层不过，删文件、报具体原因、**不调用安装程序**。

### 15.4 本次验证结果

| 项目 | 结果 |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | **130 / 130 通过**（v0.2.1 的 65 项 + 新增 65 项）；GitHub Actions 上同样通过 |
| Release 构建 | 成功，`54,824,796` 字节 |
| 包名 / 版本 | `com.mindcouncil.mind_council` / `0.3.0`（`versionCode 4`） |
| 签名 | v2 有效，证书 SHA-256 `78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948`（与前三版同一张） |
| ABI | `arm64-v8a` / `armeabi-v7a` / `x86_64` |
| 权限 | `INTERNET` + `REQUEST_INSTALL_PACKAGES` + AndroidX 动态接收器权限 |
| SHA-256 | `0cb0010767bd3ef15a77f21f3eff57bcbc1545628285d959989f6128be8a47e5` |

### 15.5 未完成 / 待你确认

1. **签名迁移**：是否换正式发行证书。换 = 必须卸载重装、会丢会议记录与 API Key；不换 = 继续用 debug 证书，能覆盖升级但不像正式发行。方案与风险见 `docs/SIGNING-MIGRATION.md`。
2. **`RELEASES_REPO_TOKEN`**：需要在 GitHub 建 fine-grained PAT（仅 `MindCouncil-Releases` 的 `Contents: Read and write`），否则正式发布步骤会被闸门拦住。
3. **真机安装验收**：本机没有 Android 设备/模拟器，安装与覆盖升级只做了单元与 Widget 层验证，**未在真机执行**。
4. 首次真正的 `v0.3.0` 公开发布未执行（等签名决定）——现在走 dry-run 只构建不发布。

---

## 16. v0.4.0 / v0.5.0：正式签名迁移与加密备份

### 16.1 为什么要拆成两个包

Android 只允许**签名相同**的 APK 覆盖升级，这是系统级保护。前四个版本用的是 Flutter 默认 debug 证书（`78428665…f51948`），它能让用户一路覆盖升级，但不能作为长期发行身份——证书在别人手里，任何拿到那个 debug keystore 的人都能签出一个「看起来是你发的更新」。

所以真正的问题不是「换不换证书」，而是「换的时候怎么不丢数据」。拆成两步：

| 版本 | 签名 | 干什么 | 能不能覆盖上一版 |
|---|---|---|---|
| v0.3.0 及更早 | debug `78428665…f51948` | 历史版本 | 能，一路覆盖 |
| **v0.4.0** | debug `78428665…f51948`（不变） | 装上它，把数据**加密导出** | ✅ 能覆盖 v0.3.0 |
| **v0.5.0** | 正式 `fa12d315…521f` | 从今往后的正式版本，导入备份继续用 | ❌ 必须先卸载 v0.4.0 |

一句话记住：**v0.4.0 负责把东西拿出来，v0.5.0 负责从今往后。**

### 16.2 加密备份做了什么

**格式**（`docs/migration/DATA_INVENTORY.md` 有完整字段级盘点）

- 文件后缀 `.mcbak`，内容是三行纯文本：`MCBAK/1` + base64(头部 JSON) + base64(密文‖GCM 标签)。不是 zip，不引入打包依赖，用文本编辑器能看出「这是个加密文件」但看不到任何内容。
- 密钥派生：PBKDF2-HMAC-SHA256，21 万次迭代，16 字节随机盐（已用 RFC 标准向量验证实现正确）。
- 加密：AES-256-GCM，12 字节随机 nonce，认证标签覆盖密文 + 头部身份字段。
- 头部里存的是**你本来就会看见的信息**：格式版本、数据 schema 版本、导出时间、各表条数、KDF 参数、盐、nonce、密文长度与摘要。改任何一位（包括盐和参数）都会让解密失败，不会被悄悄降级成弱加密。

**边界**

- 备份里**没有 API Key**。它只存在 Android `EncryptedSharedPreferences`，不进 `AppState`、不进备份、不进日志、不进界面。导入后需要重新填一次。
- 导入是**整体替换**，不是合并。合并要在 6 处引用（发言的讲者、表决的议员、提案的发起人、决议的依据……）上静默重映射 ID，一旦映射出错，你就没法确认「这条发言到底是谁说的」——那比丢数据更糟。
- 导入前必须通过校验：`seeded` 必须为 true、议员列表不能为空（否则下次启动会被「首次运行播种」冲掉）、ID 不能重复、所有引用必须存在、`artId` 必须匹配 `^[A-Za-z0-9_]{1,32}$`（防路径穿越）、条数必须和头部对得上、`schemaVersion` 不能比本机新。
- 写入是原子的：写盘前存一份回滚日志 → 写入 → **回读并逐字段深度比对** → 不一致就回滚 → 成功后清日志。中途被系统杀掉，下次启动会先读日志尝试恢复。

### 16.3 新增文件

| 文件 | 职责 |
|---|---|
| `lib/core/backup_config.dart` | 格式契约常量（魔数、版本、算法名、迭代次数、随机数长度、体积上限、建议文件名） |
| `lib/models/backup_manifest.dart` | 头部模型 + 25 个问题码 + AAD 序列化 |
| `lib/services/backup_crypto.dart` | PBKDF2 派生、AES-GCM 封装 / 解封、参数合法性、失败分类 |
| `lib/services/backup_validator.dart` | 载荷深度校验（结构、唯一性、6 条引用规则、条数交叉核对） |
| `lib/services/backup_service.dart` | 导出（含导出后立即回读自检）、只读头、容器编解码、深度比对 |
| `lib/services/backup_import_service.dart` | 导入（校验闸门 → 回滚日志 → 写入 → 回读 → 恢复模型配置 → 清日志）、崩溃恢复 |
| `lib/services/backup_file_gateway.dart` | 文件读写抽象（MethodChannel 实现 + 测试内存实现） |
| `lib/features/settings/backup_page.dart` | 数据备份页（概览 / 导出 / 导入预览 / 覆盖确认 / 结果报告） |
| `docs/migration/DATA_INVENTORY.md` | 数据盘点：6 个存储键、必迁字段、可重建字段、6 条引用规则、15 个易漏字段 |
| `docs/migration/RELEASE_SIGNING_RECORD.md` | 证书公开身份记录（不含口令） |
| `docs/migration/MIGRATION_GUIDE.md` | 换签名操作手册（9 节，含故障排查表） |
| `docs/migration/CI_SECRETS.md` | GitHub Secrets / Variables 配置与 dry-run 验证方法 |
| `tool/setup_release_secrets.ps1` | Secrets 配置脚本（运行时读文件、口令经 stdin、临时文件即删、不含任何密钥字面量） |

### 16.4 修改文件

| 文件 | 改了什么 |
|---|---|
| `lib/services/storage_service.dart` | 新增回滚日志键、原始读写、`recoverJournalIfNeeded()` |
| `lib/services/council_controller.dart` | `init()` 最先执行日志恢复（必须在 `load()` 之前）；新增 `reloadFromStorage()` |
| `lib/services/ai_config_service.dart` | 新增 `restoreImported()`：只写非敏感字段，不写 / 不清密钥 |
| `android/.../MainActivity.kt` | 新增 `mind_council/backup` 通道：`saveBackup` / `pickBackup`（系统文件选择器，64MB 上限） |
| `lib/features/archive/archive_page.dart` | 「数据」分区 + 数据备份入口 |
| `lib/core/update_config.dart` | 钉扎指纹换成正式证书；新增历史 debug 证书集合与 `requiresSignatureMigration()` |
| `lib/services/update_service.dart` | 新增 `signatureMigrationRequired` 失败码；证书不一致时先判断是不是迁移场景 |
| `android/app/build.gradle.kts` | 签名配置支持项目外的 `MINDCOUNCIL_KEY_PROPERTIES` 环境变量，并打印配置来源 |
| `lib/core/constants.dart` / `pubspec.yaml` | 版本 `0.5.0+6`；新增 `cryptography: ^2.7.0` |
| `test/widget_test.dart` | 新增「档案 → 数据备份」路径；「关于」测试改用不依赖动画静止的等待方式 |

**没有动**：会议 / 议员 / 提案 / 决议 / 表决的数据模型与序列化、`storageKey`、`schemaVersion`、模型网关、调度器、表决协议、模拟与真实双引擎。

### 16.5 本次验证结果

| 项目 | 结果 |
|---|---|
| `flutter analyze` | ✅ 0 issues |
| `flutter test` | ✅ **215 / 215 通过**（原 130 + 新增 85） |
| 加密实现正确性 | ✅ PBKDF2 与 RFC 标准向量逐字节一致（1 次 / 4096 次迭代两组） |
| 备份往返 | ✅ 全字段深度比对一致，含换行 / 引号 / emoji / 旧版无 `votes` 的记录 |
| 伪造与篡改 | ✅ 13 种篡改（改密文、改标签、改盐、改参数、改条数、改版本、截断、空文件……）全部拒绝 |
| 导入回滚 | ✅ 写盘失败 / 回读不一致都会回滚；回滚本身失败时给出中文提示而非底层异常 |
| 合成数据迁移演练（**仅逻辑层 / 自动化测试**） | ✅ 模拟卸载 → 新装播种 → 导入 → 二次冷启动，数据未被重新播种冲掉。跑在 mock 存储 + 低迭代 KDF 上，**不是真机验证** |
| v0.4.0 APK | ✅ 55,415,116 B，`0.4.0` / `versionCode 5`，v2 有效，证书 `78428665…f51948` |
| v0.5.0 **本地构建归档** APK | ✅ 55,415,116 B，`0.5.0` / `versionCode 6`，v2 有效，证书 `fa12d315…521f`，SHA-256 `b6ff8edd…abdec` |
| 旧包未动 | ✅ v0.1.0 / v0.2.0 / v0.2.1 / v0.3.0 四个 APK 哈希与之前一致 |
| GitHub Secrets 实际写入 | ✅ 5 个 Secret + `EXPECTED_CERT_SHA256` 已配置，见 `docs/migration/CI_SECRETS.md` |
| `release.yml` dry-run | ✅ run `42802593107` 全部 PASS（keystore 还原、正式签名、215 项测试、清单自洽） |
| v0.5.0 **正式公开发布** | ✅ run `42961251759`，2026-11-11T04:53:50Z；发行 APK 55,414,984 B / SHA-256 `a787287e…5767`；12 项验收 PASS。见 `docs/migration/evidence/v0.5.0-release-20261111/` |
| **真机迁移演练**（卸载 / 安装 / 导入 / 冷启动 / 异常回滚） | ⬜ **未执行** — 本机无 Android 设备 / 模拟器。**不是 PASS**；用户已知悉并接受该风险后授权发布 |

### 16.6 留给你的三件事

1. **口令**：`keystore-password.txt` 与 `key.properties` 里的口令存进密码管理器，然后删掉这两个明文文件。
2. **异地备份**：keystore 已经有两份（同盘 + 异盘），再往 U 盘或网盘放一份。**丢了 keystore 就永远无法再发能覆盖升级的新版本**，只能让所有用户卸载重装。
3. **真机验收（两项，均未完成，均不是 PASS）**：CI Secrets、dry-run、v0.5.0 与 v0.5.1 的自动化验收都已完成，但真实 Android 设备上以下两类验收**一次都没有跑过**（本机无设备 / 模拟器）：
   - **旧签名迁移**：卸载 → 安装 → 导入 → 冷启动 → 异常回滚。按 `docs/migration/MIGRATION_GUIDE.md` 走，状态见 `docs/migration/evidence/v0.5.0-migration-20261110/MIGRATION_ACCEPTANCE_REPORT.md`。
   - **v0.5.1 应用内更新**：在手机上用现有 v0.5.0，通过「档案 → 关于主脑议会 → 软件更新」检查、下载并覆盖升级，核对更新来源标签与诊断信息。自动化与接口级验证**不等于真机通过**，由用户亲自验证。
