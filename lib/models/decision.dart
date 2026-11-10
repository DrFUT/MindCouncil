import 'package:mind_council/models/interaction_mode.dart';

/// 用户裁定类型：采纳 / 拒绝 / 暂缓。
enum JudgmentType { adopt, reject, defer }

extension JudgmentTypeX on JudgmentType {
  String get label => switch (this) {
    JudgmentType.adopt => '采纳建议',
    JudgmentType.reject => '拒绝建议',
    JudgmentType.defer => '暂缓处理',
  };

  String get shortLabel => switch (this) {
    JudgmentType.adopt => '已采纳',
    JudgmentType.reject => '已拒绝',
    JudgmentType.defer => '已暂缓',
  };
}

JudgmentType judgmentFromId(String? id) {
  for (final j in JudgmentType.values) {
    if (j.name == id) return j;
  }
  return JudgmentType.defer;
}

/// 用户裁定。议会只有建议权，最终决定权属于用户。
class UserJudgment {
  UserJudgment({
    required this.type,
    required this.note,
    required this.decidedAt,
    this.actor = '用户',
  });

  final JudgmentType type;
  final String note;
  final DateTime decidedAt;
  final String actor;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'type': type.name,
    'note': note,
    'decidedAt': decidedAt.toIso8601String(),
    'actor': actor,
  };

  factory UserJudgment.fromJson(Map<String, dynamic> json) => UserJudgment(
    type: judgmentFromId(json['type'] as String?),
    note: json['note'] as String? ?? '',
    decidedAt:
        DateTime.tryParse(json['decidedAt'] as String? ?? '') ?? DateTime.now(),
    actor: json['actor'] as String? ?? '用户',
  );
}

/// 归档决议：会议 + 用户裁定的不可变快照。
class Decision {
  Decision({
    required this.id,
    required this.sessionId,
    required this.title,
    required this.mode,
    required this.decidedAt,
    required this.judgment,
    required this.recommendation,
    required this.dissent,
    required this.participantNames,
    required this.scriptKey,
  });

  final String id;
  final String sessionId;
  final String title;
  final InteractionMode mode;
  final DateTime decidedAt;
  final UserJudgment judgment;
  final String recommendation;
  final List<String> dissent;
  final List<String> participantNames;
  final String scriptKey;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'sessionId': sessionId,
    'title': title,
    'mode': mode.name,
    'decidedAt': decidedAt.toIso8601String(),
    'judgment': judgment.toJson(),
    'recommendation': recommendation,
    'dissent': dissent,
    'participantNames': participantNames,
    'scriptKey': scriptKey,
  };

  factory Decision.fromJson(Map<String, dynamic> json) => Decision(
    id: json['id'] as String? ?? '',
    sessionId: json['sessionId'] as String? ?? '',
    title: json['title'] as String? ?? '',
    mode: modeFromId(json['mode'] as String?),
    decidedAt:
        DateTime.tryParse(json['decidedAt'] as String? ?? '') ?? DateTime.now(),
    judgment: UserJudgment.fromJson(
      (json['judgment'] as Map?) != null
          ? Map<String, dynamic>.from(json['judgment'] as Map)
          : <String, dynamic>{},
    ),
    recommendation: json['recommendation'] as String? ?? '',
    dissent: _list(json['dissent']),
    participantNames: _list(json['participantNames']),
    scriptKey: json['scriptKey'] as String? ?? 'generic',
  );
}

List<String> _list(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];
