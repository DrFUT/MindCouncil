/// 提案状态。
enum ProposalStatus { pending, discussing, adopted, rejected, deferred }

extension ProposalStatusX on ProposalStatus {
  String get label => switch (this) {
    ProposalStatus.pending => '待审阅',
    ProposalStatus.discussing => '进入讨论',
    ProposalStatus.adopted => '已采纳',
    ProposalStatus.rejected => '已拒绝',
    ProposalStatus.deferred => '暂缓处理',
  };
}

ProposalStatus proposalStatusFromId(String? id) {
  for (final s in ProposalStatus.values) {
    if (s.name == id) return s;
  }
  return ProposalStatus.pending;
}

/// 议会主动提案（本原型为模拟数据，不连接天气 / 日历 / 账单等外部服务）。
class Proposal {
  Proposal({
    required this.id,
    required this.title,
    required this.source,
    required this.memberIds,
    required this.reason,
    required this.confidence,
    required this.suggestedAction,
    required this.createdAt,
    required this.status,
    this.sessionId,
    this.note = '',
  });

  final String id;
  final String title;
  final String source;
  final List<String> memberIds;
  final String reason;
  final double confidence;
  final String suggestedAction;
  final DateTime createdAt;
  ProposalStatus status;
  String? sessionId;
  String note;

  String get confidenceLabel => confidence >= 0.8
      ? '高'
      : confidence >= 0.6
      ? '中'
      : '低';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'source': source,
    'memberIds': memberIds,
    'reason': reason,
    'confidence': confidence,
    'suggestedAction': suggestedAction,
    'createdAt': createdAt.toIso8601String(),
    'status': status.name,
    'sessionId': sessionId,
    'note': note,
  };

  factory Proposal.fromJson(Map<String, dynamic> json) => Proposal(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    source: json['source'] as String? ?? '',
    memberIds: _list(json['memberIds']),
    reason: json['reason'] as String? ?? '',
    confidence: (json['confidence'] as num?)?.toDouble() ?? 0.5,
    suggestedAction: json['suggestedAction'] as String? ?? '',
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    status: proposalStatusFromId(json['status'] as String?),
    sessionId: json['sessionId'] as String?,
    note: json['note'] as String? ?? '',
  );
}

List<String> _list(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];
