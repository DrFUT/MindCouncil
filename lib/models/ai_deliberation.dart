import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';

/// 真实议事的运行阶段。UI 的阶段指示、议员状态动画都由它驱动，不随机播放。
enum SessionRunStatus {
  draft,
  preparing,
  independent,
  crossExam,
  followUp,
  /// 圆桌议事：用户主动追加的一轮真实模型研究（不会伪造结果）。
  research,
  summarizing,
  completed,
  failed,
  cancelled,
}

extension SessionRunStatusX on SessionRunStatus {
  String get label => switch (this) {
    SessionRunStatus.draft => '准备中',
    SessionRunStatus.preparing => '分析议题与调度议员',
    SessionRunStatus.independent => '议员独立分析',
    SessionRunStatus.crossExam => '交叉质疑',
    SessionRunStatus.followUp => '回应与补充研究',
    SessionRunStatus.research => '追加研究轮',
    SessionRunStatus.summarizing => '议长汇总',
    SessionRunStatus.completed => '议事完成 · 待你裁定',
    SessionRunStatus.failed => '议事未完成',
    SessionRunStatus.cancelled => '已取消',
  };

  bool get isActive => switch (this) {
    SessionRunStatus.preparing ||
    SessionRunStatus.independent ||
    SessionRunStatus.crossExam ||
    SessionRunStatus.followUp ||
    SessionRunStatus.research ||
    SessionRunStatus.summarizing => true,
    _ => false,
  };

  bool get isTerminal => switch (this) {
    SessionRunStatus.completed ||
    SessionRunStatus.failed ||
    SessionRunStatus.cancelled => true,
    _ => false,
  };
}

SessionRunStatus runStatusFromId(String? id) {
  for (final s in SessionRunStatus.values) {
    if (s.name == id) return s;
  }
  return SessionRunStatus.completed;
}

/// 会议记录中的模型 / 供应商信息。只保存非敏感字段。
class AiRunMeta {
  const AiRunMeta({
    required this.providerLabel,
    required this.model,
    required this.baseUrlHost,
    this.calls = 0,
    this.tokens = 0,
    this.startedAt,
    this.finishedAt,
    this.warnings = const <String>[],
  });

  final String providerLabel;
  final String model;
  final String baseUrlHost;
  final int calls;
  final int tokens;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final List<String> warnings;

  String get display => '$providerLabel · $model';

  AiRunMeta copyWith({
    String? providerLabel,
    String? model,
    String? baseUrlHost,
    int? calls,
    int? tokens,
    DateTime? startedAt,
    DateTime? finishedAt,
    List<String>? warnings,
  }) => AiRunMeta(
    providerLabel: providerLabel ?? this.providerLabel,
    model: model ?? this.model,
    baseUrlHost: baseUrlHost ?? this.baseUrlHost,
    calls: calls ?? this.calls,
    tokens: tokens ?? this.tokens,
    startedAt: startedAt ?? this.startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    warnings: warnings ?? this.warnings,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'providerLabel': providerLabel,
    'model': model,
    'baseUrlHost': baseUrlHost,
    'calls': calls,
    'tokens': tokens,
    'startedAt': startedAt?.toIso8601String(),
    'finishedAt': finishedAt?.toIso8601String(),
    'warnings': warnings,
  };

  factory AiRunMeta.fromJson(Map<String, dynamic> json) => AiRunMeta(
    providerLabel: json['providerLabel'] as String? ?? 'OpenAI-compatible',
    model: json['model'] as String? ?? '',
    baseUrlHost: json['baseUrlHost'] as String? ?? '',
    calls: json['calls'] as int? ?? 0,
    tokens: json['tokens'] as int? ?? 0,
    startedAt: json['startedAt'] == null
        ? null
        : DateTime.tryParse(json['startedAt'] as String? ?? ''),
    finishedAt: json['finishedAt'] == null
        ? null
        : DateTime.tryParse(json['finishedAt'] as String? ?? ''),
    warnings: _strings(json['warnings']),
  );
}

/// 议长报告中的单条议员核心观点。
class ChairView {
  const ChairView({required this.member, required this.view});

  final String member;
  final String view;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'member': member,
    'view': view,
  };

  factory ChairView.fromJson(Map<String, dynamic> json) => ChairView(
    member: json['member']?.toString() ?? '',
    view: json['view']?.toString() ?? '',
  );
}

/// 可选方案及其优缺点。
class ChairOption {
  const ChairOption({
    required this.title,
    required this.pros,
    required this.cons,
  });

  final String title;
  final List<String> pros;
  final List<String> cons;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'pros': pros,
    'cons': cons,
  };

  factory ChairOption.fromJson(Map<String, dynamic> json) => ChairOption(
    title: json['title']?.toString() ?? '',
    pros: _strings(json['pros']),
    cons: _strings(json['cons']),
  );
}

/// 结构化议长报告。
///
/// 关键约束：共识与分歧分开保存；未核实的判断进入 `speculations` 并显式标注；
/// 模型生成内容一律附带 `sourceNote`，绝不描述成已核实的外部事实。
class ChairReport {
  const ChairReport({
    required this.overview,
    required this.coreViews,
    required this.disputes,
    required this.consensus,
    required this.unresolved,
    required this.risks,
    required this.evidenceGaps,
    required this.options,
    required this.recommendation,
    required this.confidence,
    required this.confidenceBasis,
    this.speculations = const <String>[],
    this.sourceNote = defaultSourceNote,
    this.voteReferences = const <VoteReference>[],
  });

  static const String defaultSourceNote =
      '以上归纳由大语言模型生成，未经外部事实核查；标注「待验证」的内容属于推测，不应视为已核实事实。';

  final String overview;
  final List<ChairView> coreViews;
  final List<String> disputes;
  final List<String> consensus;
  final List<String> unresolved;
  final List<String> risks;
  final List<String> evidenceGaps;
  final List<ChairOption> options;
  final String recommendation;
  final String confidence;
  final String confidenceBasis;
  final List<String> speculations;
  final String sourceNote;

  /// v0.2.1：议长报告引用的正式表决结果，由结构化 VoteRecord 生成，
  /// 不由模型从发言摘要里推断。旧报告读取旧 JSON 时为空列表。
  final List<VoteReference> voteReferences;

  bool get hasStructure =>
      overview.trim().isNotEmpty && recommendation.trim().isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'overview': overview,
    'coreViews': coreViews.map((e) => e.toJson()).toList(),
    'disputes': disputes,
    'consensus': consensus,
    'unresolved': unresolved,
    'risks': risks,
    'evidenceGaps': evidenceGaps,
    'options': options.map((e) => e.toJson()).toList(),
    'recommendation': recommendation,
    'confidence': confidence,
    'confidenceBasis': confidenceBasis,
    'speculations': speculations,
    'sourceNote': sourceNote,
    'voteReferences': voteReferences.map((e) => e.toJson()).toList(),
  };

  factory ChairReport.fromJson(Map<String, dynamic> json) => ChairReport(
    overview: json['overview']?.toString() ?? '',
    coreViews: _maps(json['coreViews']).map(ChairView.fromJson).toList(),
    disputes: _strings(json['disputes']),
    consensus: _strings(json['consensus']),
    unresolved: _strings(json['unresolved']),
    risks: _strings(json['risks']),
    evidenceGaps: _strings(json['evidenceGaps']),
    options: _maps(json['options']).map(ChairOption.fromJson).toList(),
    recommendation: json['recommendation']?.toString() ?? '',
    confidence: json['confidence']?.toString() ?? '未评估',
    confidenceBasis: json['confidenceBasis']?.toString() ?? '模型未给出依据',
    speculations: _strings(json['speculations']),
    sourceNote: json['sourceNote']?.toString() ?? defaultSourceNote,
    voteReferences: _maps(json['voteReferences'])
        .map(VoteReference.fromJson)
        .toList(),
  );
}

/// 调度器产出的一次议事计划。
class DeliberationPlan {
  const DeliberationPlan({
    required this.complexity,
    required this.participantIds,
    required this.expertIds,
    required this.rounds,
    required this.budget,
    required this.reasons,
    required this.domains,
    this.committeeId,
    this.needResearch = false,
    this.riskFlagged = false,
  });

  final SessionComplexity complexity;
  final List<String> participantIds;
  final List<String> expertIds;
  final int rounds;
  final RunBudget budget;
  final List<String> reasons;
  final List<String> domains;
  final String? committeeId;
  final bool needResearch;
  final bool riskFlagged;

  bool get needsCommittee => committeeId != null;
}

/// 真实议事执行器向 UI / Controller 发出的事件。
enum DeliberationEventKind {
  stage,
  memberState,
  speech,
  vote,
  chairReport,
  /// 圆桌议事：用户主动介入形成的会议事件（同时落盘为一条 Speech）。
  userIntervention,
  finished,
  failed,
}

class DeliberationEvent {
  const DeliberationEvent({
    required this.kind,
    required this.sessionId,
    required this.stage,
    this.memberId,
    this.visualState,
    this.speech,
    this.report,
    this.message,
    this.meta,
    this.plan,
    this.vote,
    this.targetMemberId,
    this.targetSpeechId,
    this.interaction,
  });

  final DeliberationEventKind kind;
  final String sessionId;
  final SessionRunStatus stage;
  final String? memberId;
  final MemberVisualState? visualState;
  final Speech? speech;
  final ChairReport? report;
  final String? message;
  final AiRunMeta? meta;
  final DeliberationPlan? plan;

  /// v0.2.1：一位议员的结构化表决（与对应发言同时落盘）。
  final VoteRecord? vote;

  /// 圆桌议事：结构化互动关系。全部由执行器从真实 `Speech` 对象 / 模型输出
  /// 中生成，**不是**从正文里出现另一个议员名字推断出来的。
  /// 旧记录缺这些字段时一律为 null，UI 与解析器按「独立陈述」处理。
  final String? targetMemberId;
  final String? targetSpeechId;
  final String? interaction;
}

List<String> _strings(Object? value) => value is List
    ? value.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
    : <String>[];

List<Map<String, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];
