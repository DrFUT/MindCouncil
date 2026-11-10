import 'package:mind_council/models/agenda_item.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';

/// 会议状态与复杂度。
enum SessionStatus { deliberating, awaitingJudgment, judged }

extension SessionStatusX on SessionStatus {
  String get label => switch (this) {
    SessionStatus.deliberating => '议事进行中',
    SessionStatus.awaitingJudgment => '待你裁定',
    SessionStatus.judged => '已裁定',
  };
}

enum SessionComplexity { simple, standard, complex }

extension SessionComplexityX on SessionComplexity {
  String get label => switch (this) {
    SessionComplexity.simple => '简单议题 · 快速审议',
    SessionComplexity.standard => '标准议题 · 两轮审议',
    SessionComplexity.complex => '复杂议题 · 多轮辩论',
  };

  String get shortLabel => switch (this) {
    SessionComplexity.simple => '简单',
    SessionComplexity.standard => '标准',
    SessionComplexity.complex => '复杂',
  };
}

SessionStatus sessionStatusFromId(String? id) {
  for (final s in SessionStatus.values) {
    if (s.name == id) return s;
  }
  return SessionStatus.awaitingJudgment;
}

SessionComplexity complexityFromId(String? id) {
  for (final c in SessionComplexity.values) {
    if (c.name == id) return c;
  }
  return SessionComplexity.standard;
}

/// 一场议事会议（议题 + 议程 + 发言 + 总结 + 建议 + 用户裁定）。
///
/// 会议一旦创建即整体持久化；切换页面、切换模式都不会改变其内容。
/// 每场会议保存自己的模式快照，因此之后改动全局模式不会重写历史记录。
class CouncilSession {
  CouncilSession({
    required this.id,
    required this.title,
    required this.question,
    required this.mode,
    required this.createdAt,
    required this.complexity,
    required this.rounds,
    required this.participantIds,
    required this.expertIds,
    required this.committeeIds,
    required this.agenda,
    required this.speeches,
    required this.chairSummary,
    required this.dissentNotes,
    required this.recommendation,
    required this.scriptKey,
    required this.chairLabel,
    required this.status,
    this.committeeName,
    this.judgment,
    this.cautions = const [],
    this.isSimulated = true,
    this.runStatus = SessionRunStatus.completed,
    this.aiMeta,
    this.chairReport,
    this.failureNote,
    this.planReasons = const [],
    List<VoteRecord>? votes,
  }) : votes = votes == null
          ? <VoteRecord>[]
          : List<VoteRecord>.from(votes);

  final String id;
  final String title;
  final String question;
  final InteractionMode mode;
  final DateTime createdAt;
  final SessionComplexity complexity;
  final int rounds;
  final List<String> participantIds;
  final List<String> expertIds;
  final List<String> committeeIds;
  final List<AgendaItem> agenda;
  final List<Speech> speeches;
  // v0.2.0：真实议事的总结与建议在运行结束时才产生，需可写。
  String chairSummary;
  final List<String> dissentNotes;
  String recommendation;
  final String scriptKey;
  final String chairLabel;
  final String? committeeName;
  final List<String> cautions;
  final bool isSimulated;

  /// v0.2.0：真实议事的运行阶段、模型来源信息、结构化议长报告与失败说明。
  /// v0.1.0 的模拟会议读取旧 JSON 时，runStatus 默认为 completed。
  SessionRunStatus runStatus;
  AiRunMeta? aiMeta;
  ChairReport? chairReport;
  String? failureNote;
  final List<String> planReasons;

  /// v0.2.1 结构化表决。旧会议记录没有这个字段，读取时为空列表，
  /// UI 会走「旧式发言」兼容展示，不会丢失或改写原文。
  List<VoteRecord> votes;

  SessionStatus status;
  UserJudgment? judgment;

  bool get hasDissent => dissentNotes.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'question': question,
    'mode': mode.name,
    'createdAt': createdAt.toIso8601String(),
    'complexity': complexity.name,
    'rounds': rounds,
    'participantIds': participantIds,
    'expertIds': expertIds,
    'committeeIds': committeeIds,
    'agenda': agenda.map((e) => e.toJson()).toList(),
    'speeches': speeches.map((e) => e.toJson()).toList(),
    'chairSummary': chairSummary,
    'dissentNotes': dissentNotes,
    'recommendation': recommendation,
    'scriptKey': scriptKey,
    'chairLabel': chairLabel,
    'committeeName': committeeName,
    'status': status.name,
    'judgment': judgment?.toJson(),
    'cautions': cautions,
    'isSimulated': isSimulated,
    'runStatus': runStatus.name,
    'aiMeta': aiMeta?.toJson(),
    'chairReport': chairReport?.toJson(),
    'failureNote': failureNote,
    'planReasons': planReasons,
    'votes': votes.map((e) => e.toJson()).toList(),
  };

  factory CouncilSession.fromJson(Map<String, dynamic> json) => CouncilSession(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    question: json['question'] as String? ?? '',
    mode: modeFromId(json['mode'] as String?),
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    complexity: complexityFromId(json['complexity'] as String?),
    rounds: json['rounds'] as int? ?? 1,
    participantIds: _list(json['participantIds']),
    expertIds: _list(json['expertIds']),
    committeeIds: _list(json['committeeIds']),
    agenda: _maps(json['agenda']).map(AgendaItem.fromJson).toList(),
    speeches: _maps(json['speeches']).map(Speech.fromJson).toList(),
    chairSummary: json['chairSummary'] as String? ?? '',
    dissentNotes: _list(json['dissentNotes']),
    recommendation: json['recommendation'] as String? ?? '',
    scriptKey: json['scriptKey'] as String? ?? 'generic',
    chairLabel: json['chairLabel'] as String? ?? '议长（模拟）',
    committeeName: json['committeeName'] as String?,
    cautions: _list(json['cautions']),
    isSimulated: json['isSimulated'] as bool? ?? true,
    runStatus: json['runStatus'] == null
        ? SessionRunStatus.completed
        : runStatusFromId(json['runStatus'] as String?),
    aiMeta: json['aiMeta'] == null
        ? null
        : AiRunMeta.fromJson(Map<String, dynamic>.from(json['aiMeta'] as Map)),
    chairReport: json['chairReport'] == null
        ? null
        : ChairReport.fromJson(
            Map<String, dynamic>.from(json['chairReport'] as Map),
          ),
    failureNote: json['failureNote'] as String?,
    planReasons: _list(json['planReasons']),
    votes: _maps(json['votes']).map(VoteRecord.fromJson).toList(),
    status: sessionStatusFromId(json['status'] as String?),
    judgment: json['judgment'] == null
        ? null
        : UserJudgment.fromJson(
            Map<String, dynamic>.from(json['judgment'] as Map),
          ),
  );
}

List<String> _list(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];

List<Map<String, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];
