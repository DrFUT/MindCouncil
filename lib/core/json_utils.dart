/// 轻量 JSON 容错工具。
///
/// 原型没有引入 json_serializable / build_runner，模型全部手写 toJson/fromJson，
/// 这样第三方依赖只保留 shared_preferences 一个，构建更快、可读也更好。
List<String> jsonStringList(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];

List<Map<String, dynamic>> jsonMapList(Object? value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];

String jsonString(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

bool jsonBool(Object? value, [bool fallback = false]) =>
    value is bool ? value : fallback;

int jsonInt(Object? value, [int fallback = 0]) =>
    value is int ? value : fallback;

double jsonDouble(Object? value, [double fallback = 0]) =>
    value is num ? value.toDouble() : fallback;

DateTime jsonDate(Object? value) =>
    DateTime.tryParse(value is String ? value : '') ?? DateTime.now();

DateTime? jsonNullableDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
