/// 会议议程条目。
class AgendaItem {
  AgendaItem({
    required this.id,
    required this.index,
    required this.title,
    required this.note,
    this.done = false,
  });

  final String id;
  final int index;
  final String title;
  final String note;
  bool done;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'index': index,
    'title': title,
    'note': note,
    'done': done,
  };

  factory AgendaItem.fromJson(Map<String, dynamic> json) => AgendaItem(
    id: json['id'] as String? ?? '',
    index: json['index'] as int? ?? 0,
    title: json['title'] as String? ?? '',
    note: json['note'] as String? ?? '',
    done: json['done'] as bool? ?? false,
  );
}
