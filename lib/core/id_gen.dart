int _counter = 0;

/// 生成进程内唯一 id（时间戳 + 自增计数，避免同一毫秒内冲突）。
String newId(String prefix) {
  _counter = (_counter + 1) % 100000;
  return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_counter';
}
