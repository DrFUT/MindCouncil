/// 专项委员会：由常设议员与临时专家组成，针对复杂议题成立。
class Committee {
  Committee({
    required this.id,
    required this.name,
    required this.purpose,
    required this.memberIds,
    required this.expertIds,
    required this.createdAt,
    this.sourceSessionId,
  });

  final String id;
  final String name;
  final String purpose;
  final List<String> memberIds;
  final List<String> expertIds;
  final DateTime createdAt;
  final String? sourceSessionId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'purpose': purpose,
    'memberIds': memberIds,
    'expertIds': expertIds,
    'createdAt': createdAt.toIso8601String(),
    'sourceSessionId': sourceSessionId,
  };

  factory Committee.fromJson(Map<String, dynamic> json) => Committee(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '专项委员会',
    purpose: json['purpose'] as String? ?? '',
    memberIds: _list(json['memberIds']),
    expertIds: _list(json['expertIds']),
    createdAt:
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
    sourceSessionId: json['sourceSessionId'] as String?,
  );
}

List<String> _list(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];
