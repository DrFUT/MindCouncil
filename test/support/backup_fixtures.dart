import 'dart:convert';
import 'dart:typed_data';

import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/agenda_item.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/backup_manifest.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/backup_crypto.dart';

/// 测试用加密参数：10000 次迭代是允许区间的下限，
/// 单次派生约 20ms，既能跑真实 PBKDF2 又不会让测试变慢。
const int testKdfIterations = 10000;

BackupCrypto fastCrypto() => const BackupCrypto(iterations: testKdfIterations);

const String testPassword = 'correct-horse-2026';

/// 覆盖全部可选字段的样本状态。
///
/// 刻意塞入换行、引号、反引号、emoji 与超长中文，用于验证
/// 「JSON 往返不丢字符、不截断、不转义错乱」。
AppState sampleState() {
  final DateTime base = DateTime.utc(2026, 1, 5, 9, 30);

  final CouncilMember custom = CouncilMember(
    id: 'mem_custom',
    name: '自定义议员 · 「小满」',
    role: '家庭预算观察员',
    domains: <String>['家庭财务', '长期主义'],
    personality: '谨慎但不悲观，会先问「最坏情况能承受吗」',
    thinkingBias: '偏保守，容易被沉没成本影响',
    currentStatus: '待机',
    artId: 'finance',
    visualState: MemberVisualState.thinking,
    active: true,
    isCore: false,
    isCustom: true,
    modelProvider: '自定义网关',
    modelName: 'demo-model-1',
    memorySummary: '上次讨论过换车，结论是再等一年。',
    historyQuotes: <String>['先算总持有成本。', '别忘了保险和保养。'],
    analysisMethod: '先列现金流，再看极端情况',
    riskPreference: '保守',
    speakingStyle: '口语化，句子短，喜欢举例',
    permissionBoundary: '不替用户做决定，只给方案',
  );

  final CouncilMember core = CouncilMember(
    id: 'core',
    name: '主脑核心 · 零',
    role: '议长',
    domains: <String>['统筹', '归纳'],
    personality: '冷静',
    thinkingBias: '无明显倾向',
    currentStatus: '主持议事',
    artId: 'core',
    isCore: true,
  );

  final Expert expert = Expert(
    id: 'exp_tax',
    name: '税务顾问 · 简明',
    field: '个人所得税',
    reason: '议题涉及专项附加扣除',
    relatedTopics: <String>['扣除', '汇算'],
    artId: 'expert',
  );

  final Committee committee = Committee(
    id: 'com_money',
    name: '家庭财务委员会',
    purpose: '评估大额支出的现金流影响',
    memberIds: <String>['mem_custom', 'core'],
    expertIds: <String>['exp_tax'],
    createdAt: base.subtract(const Duration(days: 20)),
    sourceSessionId: 'ses_full',
  );

  final CouncilSession full = CouncilSession(
    id: 'ses_full',
    title: '要不要把年终奖一次性还房贷',
    question: '手上有一笔年终奖，是提前还房贷，还是留作应急金？\n'
        '补充：家庭月收入稳定，但明年可能换工作。',
    mode: InteractionMode.councilor,
    createdAt: base,
    complexity: SessionComplexity.complex,
    rounds: 3,
    participantIds: <String>['mem_custom', 'core'],
    expertIds: <String>['exp_tax'],
    committeeIds: <String>['com_money'],
    agenda: <AgendaItem>[
      AgendaItem(
        id: 'ag_1',
        index: 0,
        title: '现金流盘点',
        note: '列出现金、负债与月供',
        done: true,
      ),
      AgendaItem(
        id: 'ag_2',
        index: 1,
        title: '风险情景',
        note: '换工作的空窗期能撑多久',
      ),
    ],
    speeches: <Speech>[
      Speech(
        id: 'sp_1',
        speakerId: 'mem_custom',
        speakerName: '自定义议员 · 「小满」',
        speakerRole: '家庭预算观察员',
        phase: SpeechPhase.independent,
        stance: SpeechStance.support,
        content: '我倾向先留 6 个月应急金，再考虑提前还款。\n'
            '原因很简单：换工作这件事不确定，现金是唯一能立刻用的。',
        index: 0,
        at: base.add(const Duration(minutes: 2)),
        isChair: false,
        artId: 'finance',
        round: 1,
      ),
      Speech(
        id: 'sp_2',
        speakerId: 'exp_tax',
        speakerName: '税务顾问 · 简明',
        speakerRole: '税务专家',
        phase: SpeechPhase.crossExam,
        stance: SpeechStance.question,
        content: '先确认这笔奖金是否已经并入综合所得计税，'
            '否则「提前还款省下的利息」和「多缴的税」要一起算。',
        index: 1,
        at: base.add(const Duration(minutes: 6)),
        targetName: '自定义议员 · 「小满」',
        artId: 'expert',
        round: 2,
      ),
      Speech(
        id: 'sp_3',
        speakerId: 'core',
        speakerName: '议长（模拟）',
        speakerRole: '议长',
        phase: SpeechPhase.chairSummary,
        stance: SpeechStance.summary,
        content: '归纳：现金安全垫优先，剩余部分再比较提前还款收益。',
        index: 2,
        at: base.add(const Duration(minutes: 12)),
        isChair: true,
        artId: 'core',
        round: 3,
      ),
    ],
    chairSummary: '多数意见倾向先补足应急金；对提前还款的收益测算存在分歧。',
    dissentNotes: <String>['有议员认为机会成本高于房贷利率', '对税费口径尚未统一'],
    recommendation: '先保留 6 个月开支作为应急金，剩余部分再提前还款。',
    scriptKey: 'generic',
    chairLabel: '议长（模拟）',
    committeeName: '家庭财务委员会',
    cautions: <String>['换工作空窗期未量化', '提前还款可能有违约金'],
    isSimulated: false,
    runStatus: SessionRunStatus.completed,
    aiMeta: AiRunMeta(
      providerLabel: 'OpenAI-compatible',
      model: 'demo-model-1',
      baseUrlHost: 'api.example.com',
      calls: 7,
      tokens: 4210,
      startedAt: base.add(const Duration(minutes: 1)),
      finishedAt: base.add(const Duration(minutes: 13)),
      warnings: <String>['第三次调用触发重试'],
    ),
    chairReport: ChairReport(
      overview: '整体偏向保守：先建立现金安全垫，再讨论提前还款。',
      coreViews: const <ChairView>[
        ChairView(member: '小满', view: '现金优先，留足应急金'),
        ChairView(member: '简明', view: '先把税费口径算清'),
      ],
      disputes: const <String>['提前还款的实际收益率'],
      consensus: const <String>['应急金优先'],
      unresolved: const <String>['违约金具体金额未知'],
      risks: const <String>['换工作期间收入中断'],
      evidenceGaps: const <String>['缺少贷款合同条款'],
      options: const <ChairOption>[
        ChairOption(
          title: '方案 A：先补足应急金',
          pros: <String>['流动性最好'],
          cons: <String>['利息支出继续'],
        ),
      ],
      recommendation: '先补足 6 个月应急金，剩余部分提前还款。',
      confidence: '中',
      confidenceBasis: '关键条款缺失',
      speculations: const <String>['换工作概率约三成（推测，待验证）'],
      sourceNote: '以上归纳由大语言模型生成，未经外部事实核查。',
      voteReferences: const <VoteReference>[
        VoteReference(
          memberName: '小满',
          vote: VoteStance.conditionalSupport,
          position: '有条件赞成，需先补足应急金',
        ),
        VoteReference(
          memberName: '零',
          vote: VoteStance.abstain,
          position: '信息不足',
        ),
      ],
    ),
    planReasons: const <String>['涉及金额较大', '存在收入不确定性'],
    votes: <VoteRecord>[
      const VoteRecord(
        memberId: 'mem_custom',
        speechId: 'sp_1',
        memberName: '小满',
        memberRole: '家庭预算观察员',
        domains: <String>['家庭财务'],
        artId: 'finance',
        vote: VoteStance.conditionalSupport,
        position: '有条件赞成',
        reason: '应急金优先，剩余部分可以还。',
        reservation: '需要保留 6 个月开支',
        confidence: '较高',
        detailedReasoning: '我的判断分两层：第一层是安全，第二层才是收益。'
            '安全这块，换工作意味着收入会断一段时间，这段时间只能靠现金撑，'
            '房贷不会因为失业就暂停。所以应急金必须先补到 6 个月，'
            '剩下的钱再去比利率。收益这块，房贷利率是确定的支出，'
            '提前还款的收益就是省下的利息，这部分是稳的。',
        rawResponse: '{"vote":"conditional_support","position":"有条件赞成"}',
        parsed: true,
      ),
      const VoteRecord(
        memberId: 'core',
        speechId: 'sp_3',
        memberName: '零',
        memberRole: '议长',
        artId: 'core',
        vote: VoteStance.abstain,
        position: '信息不足',
        reason: '缺少贷款合同条款，无法计算违约金。',
        confidence: '低',
        missingInfo: '贷款合同中的提前还款条款',
        detailedReasoning: '我不能在缺关键信息的情况下给结论。',
        rawResponse: 'vote: abstain',
        parsed: true,
      ),
      const VoteRecord(
        memberId: 'mem_custom',
        speechId: 'sp_1',
        memberName: '小满',
        memberRole: '家庭预算观察员',
        artId: 'finance',
        vote: null,
        parsed: false,
        rawResponse: '模型回复格式异常，原文完整保留。',
      ),
    ],
    status: SessionStatus.judged,
    judgment: UserJudgment(
      type: JudgmentType.adopt,
      note: '采纳：先补急金，年底再还一部分。\n备注里有换行与「引号」。',
      decidedAt: base.add(const Duration(hours: 2)),
      actor: '用户',
    ),
  );

  final CouncilSession legacy = CouncilSession(
    id: 'ses_legacy',
    title: '旧版会议（无表决字段）',
    question: '这是一条 v0.1.0 时期的会议记录，用于验证向后兼容。',
    mode: InteractionMode.speaker,
    createdAt: base.subtract(const Duration(days: 40)),
    complexity: SessionComplexity.simple,
    rounds: 1,
    participantIds: <String>['core'],
    expertIds: const <String>[],
    committeeIds: const <String>[],
    agenda: const <AgendaItem>[],
    speeches: <Speech>[
      Speech(
        id: 'sp_legacy',
        speakerId: 'chair',
        speakerName: '议长（模拟）',
        speakerRole: '议长',
        phase: SpeechPhase.opening,
        stance: SpeechStance.neutral,
        content: '简单归纳。',
        index: 0,
        at: base.subtract(const Duration(days: 40)),
        isChair: true,
        artId: 'core',
      ),
    ],
    chairSummary: '简单归纳。',
    dissentNotes: const <String>[],
    recommendation: '按需处理。',
    scriptKey: 'generic',
    chairLabel: '议长（模拟）',
    status: SessionStatus.judged,
    judgment: UserJudgment(
      type: JudgmentType.defer,
      note: '先放着',
      decidedAt: base.subtract(const Duration(days: 39)),
    ),
  );

  return AppState(
    currentMode: InteractionMode.commander,
    members: <CouncilMember>[core, custom],
    experts: <Expert>[expert],
    committees: <Committee>[committee],
    sessions: <CouncilSession>[full, legacy],
    proposals: <Proposal>[
      Proposal(
        id: 'prop_1',
        title: '把应急金补到 6 个月',
        source: '议会提案',
        memberIds: <String>['mem_custom'],
        reason: '收入存在不确定性',
        confidence: 0.82,
        suggestedAction: '每月自动转入固定金额',
        createdAt: base.add(const Duration(hours: 3)),
        status: ProposalStatus.adopted,
        sessionId: 'ses_full',
        note: '用户批注：从下个月开始，先转 3000。',
      ),
      Proposal(
        id: 'prop_2',
        title: '整理贷款合同条款',
        source: '议会提案',
        memberIds: <String>['mem_custom', 'core'],
        reason: '关键信息缺失',
        confidence: 0.55,
        suggestedAction: '找出合同并拍照存档',
        createdAt: base.add(const Duration(hours: 4)),
        status: ProposalStatus.pending,
      ),
    ],
    decisions: <Decision>[
      Decision(
        id: 'dec_1',
        sessionId: 'ses_full',
        title: '要不要把年终奖一次性还房贷',
        mode: InteractionMode.councilor,
        decidedAt: base.add(const Duration(hours: 2)),
        judgment: UserJudgment(
          type: JudgmentType.adopt,
          note: '采纳',
          decidedAt: base.add(const Duration(hours: 2)),
        ),
        recommendation: '先保留 6 个月开支作为应急金，剩余部分再提前还款。',
        dissent: const <String>['有议员认为机会成本高于房贷利率'],
        participantNames: const <String>['主脑核心 · 零', '自定义议员 · 「小满」'],
        scriptKey: 'generic',
      ),
    ],
    lastUpdated: base.add(const Duration(hours: 5)),
    seeded: true,
    engineMode: AiEngineMode.realAi,
  );
}

AiConfig sampleAiConfig() => const AiConfig(
  baseUrl: 'https://api.example.com/v1/chat/completions',
  model: 'demo-model-1',
  providerLabel: 'OpenAI-compatible',
  hasApiKey: true,
  requestTimeoutSeconds: 60,
);

/// 一个假密钥，用于断言「备份文件里绝不能出现它」。
const String forbiddenApiKey = 'sk-should-never-appear-in-backup-0001';

/// 一份格式完全合法的备份头 JSON，供「只测导入器行为」的用例使用。
Map<String, dynamic> sampleManifestJson({
  BackupCounts counts = const BackupCounts(sessions: 2),
  int kdfIterations = testKdfIterations,
}) => <String, dynamic>{
  'formatVersion': BackupConfig.formatVersion,
  'appName': BackupConfig.appName,
  'packageName': BackupConfig.packageName,
  'sourceVersion': '0.4.0',
  'sourceVersionCode': 5,
  'dataSchemaVersion': AppConstants.schemaVersion,
  'exportedAt': DateTime.utc(2026, 2, 14, 7, 30).toIso8601String(),
  'scope': BackupConfig.scopeFull,
  'encrypted': true,
  'encryptionAlgorithm': BackupConfig.encryptionAlgorithm,
  'kdfAlgorithm': BackupConfig.kdfAlgorithm,
  'kdfIterations': kdfIterations,
  'salt': base64Encode(List<int>.filled(BackupConfig.saltLength, 7)),
  'nonce': base64Encode(List<int>.filled(BackupConfig.nonceLength, 9)),
  'cipherLength': 128,
  'cipherSha256': 'a' * 64,
  'counts': counts.toJson(),
};

Uint8List bytesOf(String text) =>
    Uint8List.fromList(utf8.encode(text));
