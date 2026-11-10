import 'package:mind_council/models/speech.dart';

/// v0.2.1 结构化表决协议。
///
/// 一次议员表决由「详细分析」与「最终表决」两部分组成：
/// - `detailedReasoning` 保存完整论证，`rawResponse` 保存原始模型响应，永不裁剪；
/// - `vote` / `position` / `reason` / `reservation` / `confidence` 是给读者快速
///   纵向比较用的简短字段。
///
/// 硬规则：`vote` **只能来自模型输出的结构化 `vote` 字段**。解析器绝不从
/// `position` / `reason` / `detailedReasoning` 的文字里推断或改写投票立场。
/// 解析失败时 `parsed=false`、`vote=null`，原文完整保留在 `rawResponse`。

/// 六种正式表决立场。
enum VoteStance {
  support,
  conditionalSupport,
  abstain,
  conditionalOpposition,
  oppose,
  uncertain,
}

extension VoteStanceX on VoteStance {
  /// 协议字段名（snake_case）。
  String get protocolId => switch (this) {
    VoteStance.support => 'support',
    VoteStance.conditionalSupport => 'conditional_support',
    VoteStance.abstain => 'abstain',
    VoteStance.conditionalOpposition => 'conditional_opposition',
    VoteStance.oppose => 'oppose',
    VoteStance.uncertain => 'uncertain',
  };

  String get label => switch (this) {
    VoteStance.support => '赞成',
    VoteStance.conditionalSupport => '有条件赞成',
    VoteStance.abstain => '弃权',
    VoteStance.conditionalOpposition => '有条件反对',
    VoteStance.oppose => '反对',
    VoteStance.uncertain => '暂无法判断',
  };

  /// 是否属于需要保留的分歧票（议长总结据此判断，不从摘要推断）。
  bool get isDissent => switch (this) {
    VoteStance.conditionalSupport ||
    VoteStance.abstain ||
    VoteStance.conditionalOpposition ||
    VoteStance.oppose ||
    VoteStance.uncertain => true,
    VoteStance.support => false,
  };

  /// 映射到 v0.1.0 既有的发言立场，只用于旧版 UI 与少数意见抽取；
  /// 真实表决立场始终以 [VoteRecord.vote] 为准。
  SpeechStance get speechStance => switch (this) {
    VoteStance.support => SpeechStance.support,
    VoteStance.conditionalSupport => SpeechStance.supplement,
    VoteStance.abstain => SpeechStance.neutral,
    VoteStance.conditionalOpposition => SpeechStance.question,
    VoteStance.oppose => SpeechStance.oppose,
    VoteStance.uncertain => SpeechStance.question,
  };
}

/// 容错解析：接受 `conditional_support` / `conditionalSupport` /
/// `conditional-support` 以及中文标签，未知值一律返回 null（绝不猜测）。
VoteStance? voteStanceFromId(String? raw) {
  if (raw == null) return null;
  // 同时归一化下划线 / 连字符 / 空格，保证协议 id（conditional_support）、
  // camelCase 与连字符写法都能命中；下划线也必须去掉，否则协议 id 自身会解析失败。
  final id = raw.trim().toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '');
  for (final stance in VoteStance.values) {
    if (id == stance.protocolId.replaceAll('_', '') ||
        id == stance.name.toLowerCase()) {
      return stance;
    }
  }
  return switch (raw.trim()) {
    '赞成' => VoteStance.support,
    '有条件赞成' => VoteStance.conditionalSupport,
    '弃权' => VoteStance.abstain,
    '有条件反对' => VoteStance.conditionalOpposition,
    '反对' => VoteStance.oppose,
    '暂无法判断' || '无法判断' => VoteStance.uncertain,
    _ => null,
  };
}

/// 一位议员的结构化表决。
class VoteRecord {
  const VoteRecord({
    required this.memberId,
    required this.speechId,
    required this.rawResponse,
    this.memberName = '',
    this.memberRole = '',
    this.domains = const <String>[],
    this.artId = 'core',
    this.vote,
    this.position = '',
    this.reason = '',
    this.reservation = '',
    this.confidence = '未评估',
    this.missingInfo = '',
    this.detailedReasoning = '',
    this.parsed = true,
  });

  final String memberId;
  final String speechId;
  final String memberName;
  final String memberRole;
  final List<String> domains;
  final String artId;

  /// null 表示没有拿到可信的结构化投票，UI 不得臆造立场。
  final VoteStance? vote;

  final String position;
  final String reason;
  final String reservation;
  final String confidence;

  /// `uncertain` 时必须说明缺少什么信息。
  final String missingInfo;

  /// 完整论证，不限制长度。
  final String detailedReasoning;

  /// 原始模型响应，解析失败也不丢失。
  final String rawResponse;
  final bool parsed;

  bool get hasReservation => reservation.trim().isNotEmpty;
  bool get hasDetailedReasoning => detailedReasoning.trim().isNotEmpty;
  bool get hasConfidence => confidence.trim().isNotEmpty;
  String get domainLabel => domains.isEmpty ? '综合判断' : domains.join(' · ');

  /// 默认展示的目标长度。解析与存储**从不裁剪**，这里只影响 UI 默认视图，
  /// 完整 `reason` / `detailedReasoning` 一律可通过展开查看，避免丢失关键风险信息。
  static const int positionDisplayLimit = 20;
  static const int reasonDisplayLimit = 80;

  String get displayPosition => _clip(position, positionDisplayLimit);
  String get displayReason => _clip(reason, reasonDisplayLimit);
  bool get isPositionTruncated => position.trim().length > positionDisplayLimit;
  bool get isReasonTruncated => reason.trim().length > reasonDisplayLimit;

  static String _clip(String value, int limit) {
    final text = value.trim();
    return text.length <= limit ? text : '${text.substring(0, limit)}…';
  }

  VoteRecord copyWith({
    String? memberId,
    String? speechId,
    String? rawResponse,
    String? memberName,
    String? memberRole,
    List<String>? domains,
    String? artId,
    VoteStance? vote,
    String? position,
    String? reason,
    String? reservation,
    String? confidence,
    String? missingInfo,
    String? detailedReasoning,
    bool? parsed,
  }) => VoteRecord(
    memberId: memberId ?? this.memberId,
    speechId: speechId ?? this.speechId,
    rawResponse: rawResponse ?? this.rawResponse,
    memberName: memberName ?? this.memberName,
    memberRole: memberRole ?? this.memberRole,
    domains: domains ?? this.domains,
    artId: artId ?? this.artId,
    vote: vote ?? this.vote,
    position: position ?? this.position,
    reason: reason ?? this.reason,
    reservation: reservation ?? this.reservation,
    confidence: confidence ?? this.confidence,
    missingInfo: missingInfo ?? this.missingInfo,
    detailedReasoning: detailedReasoning ?? this.detailedReasoning,
    parsed: parsed ?? this.parsed,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'memberId': memberId,
    'speechId': speechId,
    'rawResponse': rawResponse,
    'memberName': memberName,
    'memberRole': memberRole,
    'domains': domains,
    'artId': artId,
    'vote': vote?.protocolId,
    'position': position,
    'reason': reason,
    'reservation': reservation,
    'confidence': confidence,
    'missingInfo': missingInfo,
    'detailedReasoning': detailedReasoning,
    'parsed': parsed,
  };

  factory VoteRecord.fromJson(Map<String, dynamic> json) => VoteRecord(
    memberId: json['memberId']?.toString() ?? '',
    speechId: json['speechId']?.toString() ?? '',
    rawResponse: json['rawResponse']?.toString() ?? '',
    memberName: json['memberName']?.toString() ?? '',
    memberRole: json['memberRole']?.toString() ?? '',
    domains: _strings(json['domains']),
    artId: json['artId']?.toString() ?? 'core',
    vote: voteStanceFromId(json['vote']?.toString()),
    position: json['position']?.toString() ?? '',
    reason: json['reason']?.toString() ?? '',
    reservation: json['reservation']?.toString() ?? '',
    confidence: json['confidence']?.toString() ?? '未评估',
    missingInfo: json['missingInfo']?.toString() ?? '',
    detailedReasoning: json['detailedReasoning']?.toString() ?? '',
    parsed: json['parsed'] as bool? ?? true,
  );

  /// 解析失败时的兜底记录：立场为空、原文完整保留、不伪造任何投票。
  factory VoteRecord.fallback({
    required String memberId,
    required String speechId,
    required String rawResponse,
    String memberName = '',
    String memberRole = '',
    List<String> domains = const <String>[],
    String artId = 'core',
  }) => VoteRecord(
    memberId: memberId,
    speechId: speechId,
    rawResponse: rawResponse,
    memberName: memberName,
    memberRole: memberRole,
    domains: domains,
    artId: artId,
    detailedReasoning: rawResponse,
    parsed: false,
  );
}

/// 议长报告引用的正式表决结果。
///
/// 由解析器依据 [VoteRecord.vote] 程序化生成，不是模型从摘要文字推断，
/// 也不是对摘要的改写，因此可以作为「议长依据真实投票」的可验证证据。
class VoteReference {
  const VoteReference({
    required this.memberName,
    required this.vote,
    required this.position,
  });

  final String memberName;
  final VoteStance vote;
  final String position;

  String get line => '${memberName}：${vote.label}（${position.trim().isEmpty ? '未填写立场说明' : position.trim()}）';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'memberName': memberName,
    'vote': vote.protocolId,
    'position': position,
  };

  factory VoteReference.fromJson(Map<String, dynamic> json) {
    final stance = voteStanceFromId(json['vote']?.toString());
    return VoteReference(
      memberName: json['memberName']?.toString() ?? '',
      // 旧数据缺字段时安全回退，不伪造立场。
      vote: stance ?? VoteStance.uncertain,
      position: json['position']?.toString() ?? '',
    );
  }
}

List<String> _strings(Object? value) => value is List
    ? value.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
    : <String>[];
