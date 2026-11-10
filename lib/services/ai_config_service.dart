import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/services/secure_store.dart';

/// 模型配置服务。
///
/// 严格分离：非敏感字段（Base URL / 模型名 / 供应商标签 / 超时）写入
/// shared_preferences 的独立键；API Key 只写入 Android 安全存储。
/// 两者都不会进入 AppState 的单键 JSON（即会议记录所在的那份数据）。
class AiConfigService {
  AiConfigService({SecureKeyValueStore? secure, SharedPreferences? prefs})
    : _secure = secure ?? FlutterSecureKeyValueStore(),
      _prefs = prefs;

  final SecureKeyValueStore _secure;
  SharedPreferences? _prefs;

  Future<SharedPreferences> _instance() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<AiConfig> load() async {
    final prefs = await _instance();
    Map<String, dynamic> json = <String, dynamic>{};
    final raw = prefs.getString(AppConstants.aiConfigKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          json = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        // 配置损坏时按未配置处理，不崩溃、不吞掉密钥。
      }
    }
    final key = await _secure.read(AppConstants.apiKeySecureKey);
    return AiConfig.fromJson(
      json,
    ).copyWith(hasApiKey: key != null && key.trim().isNotEmpty);
  }

  Future<String?> readApiKey() =>
      _secure.read(AppConstants.apiKeySecureKey);

  /// 保存配置。`apiKey` 为空表示沿用已保存的密钥（便于只改模型名）。
  /// 返回值是保存后的非敏感配置快照。
  Future<AiConfig> save({
    required String baseUrl,
    required String model,
    required String providerLabel,
    String? apiKey,
    int requestTimeoutSeconds = 45,
  }) async {
    final prefs = await _instance();
    final trimmedKey = apiKey?.trim() ?? '';
    if (trimmedKey.isNotEmpty) {
      await _secure.write(AppConstants.apiKeySecureKey, trimmedKey);
    }
    final existing = await _secure.read(AppConstants.apiKeySecureKey);
    final hasKey = existing != null && existing.isNotEmpty;
    final config = AiConfig(
      baseUrl: normalizeBaseUrl(baseUrl),
      model: model.trim(),
      providerLabel: providerLabel.trim().isEmpty
          ? 'OpenAI-compatible'
          : providerLabel.trim(),
      hasApiKey: hasKey,
      requestTimeoutSeconds: requestTimeoutSeconds.clamp(5, 180),
      updatedAt: DateTime.now(),
    );
    // toJson 明确不含密钥字段。
    await prefs.setString(
      AppConstants.aiConfigKey,
      jsonEncode(config.toJson()),
    );
    return config;
  }

  /// 删除全部配置，包括安全存储中的密钥。
  Future<void> delete() async {
    final prefs = await _instance();
    await _secure.delete(AppConstants.apiKeySecureKey);
    await prefs.remove(AppConstants.aiConfigKey);
  }

  /// 从加密备份恢复**非敏感**配置（Base URL / 模型名 / 供应商标签 / 超时）。
  ///
  /// 刻意不接受也不写入任何密钥：备份里本来就没有密钥，安全存储中的现有密钥
  /// 也不会被这次恢复清除（如果用户在新机上是空密钥，恢复后仍为空，
  /// UI 会显示「未配置 API Key」，这是事实而不是缺陷）。
  Future<AiConfig> restoreImported(Map<String, dynamic> json) async {
    final prefs = await _instance();
    final AiConfig normalized = AiConfig.fromJson(json);
    await prefs.setString(
      AppConstants.aiConfigKey,
      jsonEncode(normalized.toJson()),
    );
    final key = await _secure.read(AppConstants.apiKeySecureKey);
    return normalized.copyWith(
      hasApiKey: key != null && key.trim().isNotEmpty,
    );
  }

  /// 归一化为 chat/completions 端点，不写死任何供应商。
  static String normalizeBaseUrl(String raw) {
    var value = raw.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value.endsWith('/chat/completions')) return value;
    return '$value/chat/completions';
  }
}
