import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/app_state.dart';

/// 本地持久化：整份 AppState 序列化为单个 JSON，写入 shared_preferences。
///
/// 选择单键整存的原因：本原型数据量很小，单键可避免多键之间出现
/// 「会议已写入但裁定未写入」这类不一致；App 重启后整体恢复。
class StorageService {
  Future<AppState?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(AppConstants.storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return AppState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      // 数据损坏时退回空状态，由 Controller 重新播种，而不是崩溃。
      return null;
    }
  }

  Future<void> save(AppState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.storageKey, jsonEncode(state.toJson()));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.storageKey);
  }
}
