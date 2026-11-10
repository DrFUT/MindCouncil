import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/update_manifest.dart';

/// 更新器自己的偏好设置，使用独立键，**不写入** AppState 那份会议记录 JSON，
/// 也不含任何密钥。
class UpdatePreferences {
  UpdatePreferences({SharedPreferences? prefs}) : _prefs = prefs;

  static const String autoCheckKey = 'mind_council.update.auto_check.v1';
  static const String lastCheckKey = 'mind_council.update.last_check_at.v1';
  static const String cachedManifestKey = 'mind_council.update.last_manifest.v1';

  SharedPreferences? _prefs;

  Future<SharedPreferences> _instance() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<bool> autoCheckEnabled() async {
    final prefs = await _instance();
    // 默认开启：启动时最多检查一次，且受频率限制约束。
    return prefs.getBool(autoCheckKey) ?? true;
  }

  Future<void> setAutoCheckEnabled(bool value) async {
    final prefs = await _instance();
    await prefs.setBool(autoCheckKey, value);
  }

  Future<DateTime?> lastCheckAt() async {
    final prefs = await _instance();
    final String? raw = prefs.getString(lastCheckKey);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  Future<void> recordCheck(DateTime at) async {
    final prefs = await _instance();
    await prefs.setString(lastCheckKey, at.toIso8601String());
  }

  /// 缓存上一次成功拿到的清单，供离线时展示「上次检查到的版本」。
  Future<void> cacheManifest(UpdateManifest manifest) async {
    final prefs = await _instance();
    await prefs.setString(cachedManifestKey, jsonEncode(manifest.toJson()));
  }

  Future<UpdateManifest?> cachedManifest() async {
    final prefs = await _instance();
    final String? raw = prefs.getString(cachedManifestKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      // 缓存也要过同一套校验：缓存文件被篡改同样不可信。
      return UpdateManifest.parse(decoded, allowPrerelease: true);
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    final prefs = await _instance();
    await prefs.remove(lastCheckKey);
    await prefs.remove(cachedManifestKey);
  }

  /// 启动检查的频率限制：距离上次检查不足 [UpdateConfig.autoCheckInterval]
  /// 就不重复请求。
  static bool isAutoCheckDue(DateTime? last, {DateTime? now}) {
    if (last == null) return true;
    final DateTime current = now ?? DateTime.now();
    if (current.isBefore(last)) return true;
    return current.difference(last) >= UpdateConfig.autoCheckInterval;
  }
}
