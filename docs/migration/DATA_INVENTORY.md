# 主脑议会 · 用户数据盘点（v0.4.0 迁移前置）

> 目的：在写任何备份代码之前，先把「用户数据到底存在哪、由哪些字段组成、彼此如何关联」
> 逐项查清。签名迁移会强制卸载重装，一旦导出范围漏了字段，用户的历史会议就是真的没了。
>
> 本文所有结论均来自逐文件通读源码（模型 / 服务 / 控制器 / 种子数据），不是推测。
> 盘点基线：`v0.3.0`（versionCode 4）、`schemaVersion = 2`、包名 `com.mindcouncil.mind_council`。

---

## 1. 所有用户数据存在哪里？

App **没有数据库**（没有 sqflite / drift / isar），**没有外部数据文件**，**没有附件目录**。
全部持久化只有 3 个物理位置、6 个键：

| # | 物理位置 | 键名 | 内容 | 敏感 |
|---|---|---|---|---|
| 1 | `SharedPreferences`（XML） | `mind_council.state.v1` | **整份 `AppState` 单键 JSON**：议员、专家、委员会、会议、提案、决议、模式、引擎模式 | 中（含用户提问与裁定原文） |
| 2 | `SharedPreferences` | `mind_council.ai_config.v2` | 模型 Base URL、模型名、供应商标签、超时 | 低（无密钥） |
| 3 | `EncryptedSharedPreferences`（Android Keystore） | `mind_council.api_key.v2` | **API Key 明文**（由 Keystore 保护） | **高** |
| 4 | `SharedPreferences` | `mind_council.update.auto_check.v1` | 自动检查更新开关 | 无 |
| 5 | `SharedPreferences` | `mind_council.update.last_check_at.v1` | 上次检查时间 | 无 |
| 6 | `SharedPreferences` | `mind_council.update.last_manifest.v1` | 最近一次清单快照缓存 | 无 |

关键事实：

- **单键整存**。`StorageService` 把整份 `AppState` 序列化成一个 JSON 字符串写进键 1，
  一次 `setString` 要么整体成功、要么整体失败，不存在「会议写了但裁定没写」的中间态。
  备份因此只需处理**一个**数据单元，不必做多表事务。
- **键 1 的键名永不改**（`mind_council.state.v1`），`schemaVersion` 独立演进。
  这是 v0.1.0 用户升级到 v0.3.0 无损的机制，v0.4.0 也必须继续遵守。
- 键 4/5/6 是 v0.3.0 更新器引入的**设备相关偏好**，不是用户创作内容，不参与备份。
- 键 3 在 `EncryptedSharedPreferences` 里，跨设备/跨安装**不可复制**，见第 4 节。

---

## 2. 哪些数据必须迁移？

必须迁移 = 「用户亲手创建或亲手修改过、丢了无法重建」的内容。
下面按容器逐字段列出，并标注导出必要性。

### 2.1 `AppState`（顶层 11 个字段）

| 字段 | 类型 | 必须迁移 | 说明 |
|---|---|---|---|
| `schemaVersion` | int | **是** | 备份要记录来源版本，导入时做兼容判断 |
| `currentMode` | enum | 是 | 用户最后所在的交互模式 |
| `members` | `List<CouncilMember>` | **是** | 含用户新增的自定义议员 |
| `experts` | `List<Expert>` | **是** | 临时专家，用户不可直接编辑但会累积 |
| `committees` | `List<Committee>` | **是** | 专项委员会 |
| `sessions` | `List<CouncilSession>` | **是** | 核心资产：全部会议记录 |
| `proposals` | `List<Proposal>` | **是** | 提案与 `note` 批注 |
| `decisions` | `List<Decision>` | **是** | 归档决议（会议 + 裁定的不可变快照） |
| `lastUpdated` | DateTime | 是（记录用） | 导入后由导入时间覆盖 |
| `seeded` | bool | **是（见风险 R1）** | 决定启动时是否重新播种 |
| `engineMode` | enum | 是 | 模拟议事 / 真实 AI |

### 2.2 `CouncilSession`（28 个字段，最容易被漏的一类）

| 分组 | 字段 | 必须迁移 | 备注 |
|---|---|---|---|
| 标识 | `id` | **是** | 主键，被 `Decision.sessionId`、`Proposal.sessionId`、`Committee.sourceSessionId` 引用 |
| 议题 | `title`、`question`、`mode`、`complexity`、`rounds`、`createdAt` | **是** | `question` 是用户输入的原始议题原文 |
| 参与者 | `participantIds`、`expertIds`、`committeeIds` | **是** | 引用 `members` / `experts` / `committees` 的 id |
| 议程 | `agenda`（`List<AgendaItem>`，5 字段/条） | **是** | 含 `done` 勾选状态 |
| 发言 | `speeches`（`List<Speech>`，14 字段/条） | **是** | 核心内容 |
| 结论 | `chairSummary`、`recommendation`、`dissentNotes`、`cautions` | **是** | `dissentNotes` / `cautions` 是分歧与风险提示，最常被漏 |
| 脚本 | `scriptKey`、`chairLabel`、`committeeName` | **是** | 决定旧版 UI 的兼容渲染路径 |
| 状态 | `status`、`judgment`（`UserJudgment`，4 字段） | **是** | `judgment` 是用户裁定原文 |
| 引擎 | `isSimulated`、`runStatus`、`aiMeta`（8 字段）、`failureNote` | **是** | `failureNote` 记录「议事未完成」的原因，漏了会把失败会议伪装成成功 |
| 结构 | `chairReport`（`ChairReport`，14 字段） | **是** | 含 `voteReferences`、`speculations`、`sourceNote` |
| 结构化表决 | `votes`（`List<VoteRecord>`，15 字段/条） | **是** | v0.2.1 新增，含不裁剪的 `detailedReasoning` 与 `rawResponse` |
| 调度 | `planReasons` | **是** | 调度器给出的选人理由 |

### 2.3 其余容器

| 容器 | 字段数 | 必须迁移的字段 |
|---|---|---|
| `Speech` | 14 | 全部（`id`/`speakerId`/`speakerName`/`speakerRole`/`phase`/`stance`/`content`/`index`/`at`/`targetName`/`isUser`/`isChair`/`artId`/`round`） |
| `VoteRecord` | 15 | 全部（`rawResponse` 与 `detailedReasoning` **不得裁剪**，否则违反「原文永不丢失」约定） |
| `CouncilMember` | 20 | 全部，尤其 4 个人格维度 `analysisMethod`/`riskPreference`/`speakingStyle`/`permissionBoundary`、`memorySummary`、`historyQuotes`、`active`、`isCustom`、`artId` |
| `Expert` | 6 | 全部 |
| `Committee` | 7 | 全部 |
| `Proposal` | 11 | 全部，尤其 `note`（用户批注）与 `sessionId` |
| `Decision` | 10 | 全部，尤其 `judgment`、`dissent`、`participantNames` |
| `AiRunMeta` | 8 | 全部（只含 `baseUrlHost`，**不含完整 URL、不含密钥**） |
| `ChairReport` | 14 | 全部 |
| `AgendaItem` | 5 | 全部 |
| `UserJudgment` | 4 | `type`/`note`/`decidedAt`/`actor` |

**导出实现硬约束**：备份载荷直接使用各模型的 `toJson()`，**不手写字段白名单**。
`toJson()` 是唯一已与 `fromJson()` 对齐的序列化入口，手写白名单必然随版本演进漏字段。
唯一需要额外处理的是「不得进入备份」的字段（见第 4 节）。

---

## 3. 哪些数据可以重新生成？

| 数据 | 何时可重新生成 | 备份策略 |
|---|---|---|
| `members` / `experts` / `committees` / `proposals` / 3 场演示 `sessions` | 仅当 `seeded == false` 或 `members.isEmpty` 时由 `_bootstrap()` 用 `lib/data/seed_data.dart` 重建 | **仍然导出**。用户可能改过议员名字与人格，重建会丢掉这些修改 |
| `MemberVisualState`（`visualState`） | 每次 UI 交互都会改，属于瞬时表现 | 导出（随 `toJson` 自然带出），导入后无副作用 |
| `lastUpdated` | 每次 `_commit()` 刷新 | 导出但不信任，导入时重写 |
| 更新器三键（`auto_check` / `last_check_at` / `last_manifest`） | 完全设备相关，重装后自动重建 | **不导出** |
| 清单缓存里的 APK 下载临时文件（`updates/` 目录下 `.part`） | 可重新下载 | **不导出**，导入时也不触碰 |
| `assets/mindlings/*.png`（57 张，9 个 `artId` × 7 状态中的实际子集） | 打包在 APK 内 | **不导出**。备份只保存 `artId` 字符串引用，导入端若遇到未知 `artId`，`MindlingMeta.normalize()` 会回退到 `expert` 素材 |
| 会议中的议员姓名快照（`Speech.speakerName` / `Decision.participantNames`） | 不可靠：议员可能已改名 | **必须导出**。这是「议员改名后历史记录仍显示当时姓名」的唯一依据 |

---

## 4. 哪些数据位于 Flutter 安全存储？

只有一个值：**API Key**，键 `mind_council.api_key.v2`，实现为
`FlutterSecureKeyValueStore` → `FlutterSecureStorage(encryptedSharedPreferences: true)`，
由 Android Keystore 生成的硬件/软件密钥保护。

结论与决策：

1. **API Key 不进备份。** 它不是「用户创作内容」，而是一把可重新申请的凭据；
   一旦被导出成文件，加密备份就等于变成了「密钥搬运工」，风险远大于收益。
   用户任务书也明确要求「备份中不得包含 API Key」。
2. 备份文件里**不出现**该键名、不出现任何形如 `sk-…` 的字符串。
   导出实现会额外做一次「明文载荷不含密钥字段名」的断言。
3. `mind_council.ai_config.v2`（Base URL / 模型名 / 超时）非敏感，**可以导出**，
   便于换机后不用重填。但它含自定义第三方地址，属于用户配置，导入后需在 UI 上提示。
4. 导入完成后，UI 必须明确提示「API Key 不会随备份恢复，请重新填写」，
   而不是让 `hasApiKey = false` 静默显示成「已配置」。
5. 跨签名卸载重装**必然**丢失 Keystore 中的密钥（卸载会清 Keystore 条目），
   这是平台行为，不是本项目缺陷，必须写进迁移手册。

---

## 5. 是否有数据库外部文件或附件？

**没有。** 已逐项核对：

- 无数据库文件（无 sqflite/drift/isar 依赖，`pubspec.yaml` 与 `pub.lock` 均无）。
- 无用户导入的图片 / 音频 / PDF；`assets/mindlings/` 是随包资源，只读。
- 无外部存储写入：`getExternalStorageDirectory` / `MediaStore` / `SAF` 均未使用；
  全项目唯一的文件写入是更新器在 `getExternalFilesDir` 下的 APK 下载临时文件。
- `CounciSession` 与 `Proposal` 没有任何 `attachments` / `files` / `path` 字段。

因此备份是一个**纯 JSON 自包含容器**，不存在「数据库 + 附件」双轨一致性问题，
也不存在路径穿越风险来源（导入端仍会拒绝任何疑似路径的字段值，作为纵深防御）。

**由此得出导入端必须防的只有一类问题**：JSON 结构、加密完整性与 ID 引用一致性。

---

## 6. 数据之间如何关联？

```
AppState
├── members ──────────────┐  id
├── experts ──────────┐   │  id
├── committees ───┐   │   │  id
│                 │   │   │
├── sessions ─────┼───┼───┼──► participantIds → members.id
│   │             │   │   └──► expertIds      → experts.id
│   │             │   └──────► committeeIds   → committees.id
│   │             │
│   ├── agenda[]                     （仅会议内引用，无跨容器引用）
│   ├── speeches[] ──► speakerId ────► members.id / experts.id
│   │                              └► 保留字：'chair' / 'user' / 'core'
│   ├── votes[] ─────► speechId ─────► speeches[].id（同会议内）
│   │                memberId ──────► members.id
│   ├── judgment                     （内嵌，无引用）
│   ├── chairReport
│   │   └── voteReferences           （姓名快照，无 id 引用）
│   └── aiMeta                       （无引用）
│
├── proposals ──► memberIds ────────► members.id
│             └─► sessionId ────────► sessions.id（可空）
│
├── decisions ──► sessionId ────────► sessions.id（强引用）
│             └─► participantNames   （姓名快照，无 id 引用）
│
└── committees ──► memberIds / expertIds / sourceSessionId
```

必须校验的 6 条引用规则：

| # | 引用 | 缺失后果 | 导入策略 |
|---|---|---|---|
| R1 | `sessions[].participantIds` → `members.id` | 会议详情页议员头像/名字区域留空 | 允许缺失（历史议员可能已被删除），记 `warning` |
| R2 | `sessions[].expertIds` / `committeeIds` | 专家卡片、委员会标签不渲染 | 允许缺失，记 `warning` |
| R3 | `speeches[].speakerId` → `members.id` / `experts.id` | 发言失去头像与当前人格，正文仍在 | 允许缺失，记 `warning`；保留字 `chair`/`user`/`core` **不算**缺失 |
| R4 | `votes[].speechId` → 同会议 `speeches[].id` | 表决卡找不到对应发言 | **error**（数据自相矛盾） |
| R5 | `decisions[].sessionId` → `sessions.id` | 档案页决议点不开 | **error** |
| R6 | `proposals[].sessionId` → `sessions.id` | 提案关联会议失效 | `sessionId` 非空时 **error**，为空放行 |

> R4/R5/R6 之所以定为 error：这三类引用由程序在同一事务里写入，正常数据不可能断。
> 断了说明备份被篡改或拼装过，必须拒绝导入而不是「尽力修复」。

---

## 7. 是否存在导出时容易遗漏的字段？

容易漏，且已确认存在于模型里的字段（全部会随 `toJson()` 导出，此处仅作清单与测试断言依据）：

| # | 字段 | 位置 | 为什么容易漏 |
|---|---|---|---|
| E1 | `votes[].rawResponse` + `detailedReasoning` | `VoteRecord` | 体积大，最容易被"为了省空间"裁掉；裁掉即违反「原文永不丢失」 |
| E2 | `chairReport.voteReferences` | `ChairReport` | v0.2.1 新增的嵌套列表，容易只导出 `overview` |
| E3 | `chairReport.speculations` / `sourceNote` | `ChairReport` | 免责说明，漏了会让"推测"看起来像"已核实" |
| E4 | `failureNote` + `runStatus` | `CouncilSession` | 只导成功会议，会把失败会议伪装成完成 |
| E5 | `dissentNotes` / `cautions` | `CouncilSession` | 顶层列表，非正文段落 |
| E6 | `planReasons` | `CouncilSession` | 调度理由，纯 `List<String>` |
| E7 | `aiMeta.baseUrlHost` / `calls` / `tokens` / `warnings` | `AiRunMeta` | 嵌套对象，且**不得**导出完整 URL |
| E8 | `members[].analysisMethod` / `riskPreference` / `speakingStyle` / `permissionBoundary` | `CouncilMember` | v0.2.0 新增，用户可编辑的人格四维 |
| E9 | `members[].memorySummary` / `historyQuotes` | `CouncilMember` | 记忆摘要与历史引语 |
| E10 | `agenda[].done` | `AgendaItem` | 单布尔，容易只导 `title` |
| E11 | `proposals[].note` | `Proposal` | 用户批注 |
| E12 | `judgment.actor` | `UserJudgment` | 恒为「用户」，但字段存在就必须保留 |
| E13 | `seeded` | `AppState` | 漏了会触发重新播种，把导入的数据冲掉（见 R1 风险） |
| E14 | `scriptKey` / `chairLabel` / `committeeName` | `CouncilSession` | 旧版 UI 兼容渲染的开关 |
| E15 | `isSimulated` / `engineMode` | Session / AppState | 决定"模拟议事/真实 AI"标签，漏了等于篡改事实陈述 |

防漏手段（写进实现，不靠人工核对）：

1. 导出后**重新读取**备份文件、解密、`AppState.fromJson()` 重建，
   与内存中的 `AppState.toJson()` 做**深度逐字段比对**；不一致直接判失败。
2. 单元测试对每个容器断言「`toJson()` 的键集合 == 模型声明的字段集合」，
   新增字段忘了进 `toJson` 时测试立刻红。
3. 测试数据刻意填满所有可选字段（长中文、emoji、换行、引号、`null`），
   空值分支不会掩盖漏字段问题。

---

## 8. 导入时是否存在 ID 冲突或数据覆盖风险？

`newId(prefix)` = `prefix_<microsecondsSinceEpoch>_<自增计数>`。
时间戳跨设备几乎不会碰撞，但**同一份备份导入两次**必然产生完全相同的 id。
因此冲突不是"概率问题"，而是"一定会发生"。

### 8.1 三种导入模式与风险

| 模式 | 行为 | 风险 | v0.4.0 决策 |
|---|---|---|---|
| 替换（Replace） | 丢弃当前数据，整体换成备份内容 | 当前数据**不可恢复地**丢失 | **默认模式，但必须二次确认 + 要求用户输入备份密码** |
| 合并（Merge） | 保留当前数据，追加备份内容 | 同源重复导入会产生重复会议、重复议员 | **本版不做**（见下） |
| 预览（Preview） | 只解析、只统计，不写盘 | 无 | **必做**，导入流程第一步 |

**本版只做「替换 + 预览」，不做合并。** 理由：

- 合并必须解决 id 重映射：`sessions[].participantIds`、`speeches[].speakerId`、
  `votes[].speechId`、`decisions[].sessionId`、`proposals[].sessionId`、
  `committees[].memberIds` 六处引用要一起重写，还要判断「备份里的议员」与
  「本机的议员」是不是同一个人（同名不同 id？同 id 不同人格？）。
  一旦判断错，就会出现「发言挂到别人头上」这种比丢数据更难发现的问题。
- 用户当前的真实需求是**跨签名迁移**（卸载重装后恢复），不是多设备同步。
  用「替换」能满足目标且语义清晰：要么恢复，要么不恢复。
- 任务书要求「不允许凭猜测编写一个只覆盖部分字段的备份功能」，
  同理也不允许凭猜测写一个会静默改 id 的合并功能。

### 8.2 替换模式下的具体检查

| # | 检查 | 处理 |
|---|---|---|
| C1 | 备份内 `members[].id` 自身重复 | **error**，拒绝 |
| C2 | 备份内 `sessions[].id` 重复 | **error**，拒绝 |
| C3 | 备份内 `decisions[].id` 重复 / `proposals[].id` 重复 | **error**，拒绝 |
| C4 | 同一会议内 `speeches[].id` 重复 | **error**，拒绝 |
| C5 | 引用完整性 R4/R5/R6 | **error**，拒绝 |
| C6 | `members` 为空 或 `seeded == false` | **拒绝导入**（风险 R1，见下） |
| C7 | `dataSchemaVersion > schemaVersion`（来自更高版本） | **error**，拒绝并提示先升级 App |
| C8 | 当前设备已有数据 | 强制二次确认，文案必须写明「将覆盖 N 场会议 / M 条决议，覆盖后无法撤销」 |

### 8.3 风险 R1（必须专门防的一个坑）

`CouncilController.init()` 的判定是：

```dart
if (loaded == null || !loaded.seeded || loaded.members.isEmpty) {
  await _bootstrap();   // 会用种子数据整体覆盖，把导入的会议全冲掉
}
```

也就是说：**只要导入后的状态满足「`seeded == false` 或 `members` 为空」，
下一次冷启动就会静默重新播种，用户会看到"导入成功了，但会议都没了"。**
因此导入前必须在 staging 阶段强制校验 `seeded == true && members.isNotEmpty`，
不满足就拒绝导入，而不是"帮用户补一个 seeded = true"（那会让状态与备份声明不一致）。

### 8.4 原子性

导入流程必须做到「要么完整替换，要么原数据一点没变」：

1. 解密 + 解析 + 全部校验都在**内存或临时 staging** 中完成；
2. 校验全通过后，先把**当前状态**完整写一份回滚快照（应用私有目录，不导出）；
3. 一次性 `setString` 写入新状态；
4. 重新 `load()` 并比对，确认写盘成功；
5. 任一步失败 → 用回滚快照恢复，并明确告知「已恢复原数据」。

绝不出现"删了旧数据、写新数据失败"的中间态。

---

## 9. 盘点结论：备份必须覆盖的完整范围

一份 `.mcbak` 备份的载荷 = 下列内容的完整 JSON（全部来自 `toJson()`）：

- `state`：`AppState.toJson()` 全量（11 顶层 + 上述所有嵌套容器，含 `seeded`）
- `aiConfig`：`mind_council.ai_config.v2` 的非敏感字段（`AiConfig.toJson()`，无密钥）
- 明确排除：`mind_council.api_key.v2`、更新器三键、APK 临时文件、打包资源

并且「完整性」不能只靠导出时自信，必须靠**导出后立刻回读重建 + 深度比对**证明。
这一点作为第四阶段自动化测试的第一条断言。

---

## 10. 与签名迁移的关系（为什么这份盘点决定迁移方案）

| 迁移步骤 | 依赖本盘点的哪个结论 |
|---|---|
| 卸载旧版前导出备份 | 第 9 节：单键 JSON，一个文件就能装下全部用户内容 |
| 新签名安装后导入 | 第 8.2 节 C6 + R1：必须校验 `seeded`，否则数据被播种冲掉 |
| API Key 需重填 | 第 4 节：Keystore 随卸载清空，不可导出 |
| 备份文件可跨设备 | 第 5 节：无外部文件，纯 JSON 自包含，跨机型无路径依赖 |
| 不担心附件丢失 | 第 5 节：项目内不存在任何附件机制 |

盘点完成，进入第二阶段：`.mcbak` 加密容器与导出/导入服务实现。
