/// 发言阶段与立场。
enum SpeechPhase {
  opening,
  independent,
  crossExam,
  followUp,
  chairSummary,
  user,
}

extension SpeechPhaseX on SpeechPhase {
  String get label => switch (this) {
    SpeechPhase.opening => '开场',
    SpeechPhase.independent => '独立分析',
    SpeechPhase.crossExam => '交叉质疑',
    SpeechPhase.followUp => '补充质询',
    SpeechPhase.chairSummary => '议长总结',
    SpeechPhase.user => '用户发言',
  };
}

enum SpeechStance { support, oppose, neutral, question, supplement, summary }

extension SpeechStanceX on SpeechStance {
  String get label => switch (this) {
    SpeechStance.support => '支持',
    SpeechStance.oppose => '反对',
    SpeechStance.neutral => '中立',
    SpeechStance.question => '质疑',
    SpeechStance.supplement => '补充',
    SpeechStance.summary => '归纳',
  };
}

SpeechStance stanceFromId(String? id) {
  for (final s in SpeechStance.values) {
    if (s.name == id) return s;
  }
  return SpeechStance.neutral;
}

SpeechPhase phaseFromId(String? id) {
  for (final p in SpeechPhase.values) {
    if (p.name == id) return p;
  }
  return SpeechPhase.independent;
}

/// 一条议事发言。
///
/// 每条发言都保留角色、姓名、立场、阶段，因此会议页不是「聊天界面换头像」，
/// 而是可以读出议事结构的记录。
class Speech {
  Speech({
    required this.id,
    required this.speakerId,
    required this.speakerName,
    required this.speakerRole,
    required this.phase,
    required this.stance,
    required this.content,
    required this.index,
    required this.at,
    this.targetName,
    this.isUser = false,
    this.isChair = false,
    this.artId = 'core',
    this.round = 0,
    this.targetMemberId,
    this.sourceSpeechId,
    this.interaction,
  });

  final String id;
  final String speakerId;
  final String speakerName;
  final String speakerRole;
  final SpeechPhase phase;
  final SpeechStance stance;
  final String content;
  final int index;
  final DateTime at;
  final String? targetName;
  final bool isUser;
  final bool isChair;
  final String artId;

  /// 辩论轮次（1 = 独立分析，2 = 交叉质疑，3 = 回应 / 补充研究）。
  final int round;

  /// 圆桌议事的可选结构化互动关系（v0.5.1 之后的新记录才有）。
  /// `targetName` 仅供阅读展示；真正的判定依据是这个议员 ID / 发言 ID。
  /// 旧记录没有这些字段，读取时为 null，绝不根据正文里的名字反推关系。
  final String? targetMemberId;
  final String? sourceSpeechId;
  final String? interaction;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'speakerId': speakerId,
    'speakerName': speakerName,
    'speakerRole': speakerRole,
    'phase': phase.name,
    'stance': stance.name,
    'content': content,
    'index': index,
    'at': at.toIso8601String(),
    'targetName': targetName,
    'isUser': isUser,
    'isChair': isChair,
    'artId': artId,
    'round': round,
    'targetMemberId': targetMemberId,
    'sourceSpeechId': sourceSpeechId,
    'interaction': interaction,
  };

  factory Speech.fromJson(Map<String, dynamic> json) => Speech(
    id: json['id'] as String? ?? '',
    speakerId: json['speakerId'] as String? ?? '',
    speakerName: json['speakerName'] as String? ?? '',
    speakerRole: json['speakerRole'] as String? ?? '',
    phase: phaseFromId(json['phase'] as String?),
    stance: stanceFromId(json['stance'] as String?),
    content: json['content'] as String? ?? '',
    index: json['index'] as int? ?? 0,
    at: DateTime.tryParse(json['at'] as String? ?? '') ?? DateTime.now(),
    targetName: json['targetName'] as String?,
    isUser: json['isUser'] as bool? ?? false,
    isChair: json['isChair'] as bool? ?? false,
    artId: json['artId'] as String? ?? 'core',
    round: json['round'] as int? ?? 0,
    targetMemberId: json['targetMemberId'] as String?,
    sourceSpeechId: json['sourceSpeechId'] as String?,
    interaction: json['interaction'] as String?,
  );
}
