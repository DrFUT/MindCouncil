/// 临时专家：根据议题被邀请加入，不占用常设席位。
class Expert {
  Expert({
    required this.id,
    required this.name,
    required this.field,
    required this.reason,
    required this.relatedTopics,
    this.artId = 'expert',
  });

  final String id;
  final String name;
  final String field;
  final String reason;
  final List<String> relatedTopics;
  final String artId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'field': field,
    'reason': reason,
    'relatedTopics': relatedTopics,
    'artId': artId,
  };

  factory Expert.fromJson(Map<String, dynamic> json) => Expert(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '临时专家',
    field: json['field'] as String? ?? '',
    reason: json['reason'] as String? ?? '',
    relatedTopics: _list(json['relatedTopics']),
    artId: json['artId'] as String? ?? 'expert',
  );
}

List<String> _list(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];
