import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/services/ai_config_service.dart';
import 'package:mind_council/services/interfaces.dart';

/// OpenAI-compatible 模型网关。
///
/// 所有网络请求都集中在这里，Widget 不允许直接调用 API。
/// 安全约定：
/// - Authorization 头只在一次 HTTP 请求中临时构造，不写入任何持久化对象；
/// - 异常 / 连接测试结果只包含状态码与安全文案，不含密钥、请求头或响应体；
/// - 连接测试发起真实模型请求，绝不用模拟结果伪装成功。
class OpenAiCompatibleModelProvider implements ModelProvider {
  OpenAiCompatibleModelProvider({
    required this.config,
    http.Client? client,
    int maxRetries = 2,
    Duration retryDelay = const Duration(milliseconds: 250),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _maxRetries = maxRetries.clamp(0, 5),
       _retryDelay = retryDelay;

  final AiConfigService config;
  final http.Client _client;
  final bool _ownsClient;
  final int _maxRetries;
  final Duration _retryDelay;

  @override
  String get displayName => 'OpenAI-compatible（真实 AI）';

  @override
  bool get isRealAi => true;

  @override
  List<ModelOption> availableModels() => const <ModelOption>[
    ModelOption(
      id: 'custom',
      name: '自定义模型',
      note: '模型名称与地址由「模型配置」页决定，不绑定任何供应商。',
    ),
  ];

  /// 保留 v0.1.0 的 ModelProvider 契约；真实议事走 [chat]。
  @override
  Future<String> complete(String prompt) async =>
      (await chat(system: _defaultSystem, user: prompt)).text;

  static const String _defaultSystem =
      '你是主脑议会的一员，只提供分析与建议，不替用户作决定，也不执行任何现实操作。';

  /// 单次模型调用。仅对网络 / 超时 / 429 / 5xx 做有限次数的自动重试。
  Future<ModelReply> chat({
    required String system,
    required String user,
    int maxTokens = 900,
    Duration? timeout,
    int? maxRetriesOverride,
  }) async {
    final cfg = await config.load();
    final apiKey = await config.readApiKey();
    if (!cfg.isComplete || apiKey == null || apiKey.isEmpty) {
      throw const ModelException(
        ModelErrorKind.notConfigured,
        '模型配置不完整，未发起请求。',
      );
    }

    final endpoint = AiConfigService.normalizeBaseUrl(cfg.baseUrl);
    final body = jsonEncode(<String, dynamic>{
      'model': cfg.model,
      'messages': <Map<String, String>>[
        <String, String>{'role': 'system', 'content': system},
        <String, String>{'role': 'user', 'content': user},
      ],
      'temperature': 0.7,
      'max_tokens': maxTokens,
      'stream': false,
    });
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Authorization': 'Bearer $apiKey',
    };
    final limit = (maxRetriesOverride ?? _maxRetries).clamp(0, 5) + 1;
    var attempt = 0;

    while (attempt < limit) {
      attempt++;
      try {
        final response = await _client
            .post(Uri.parse(endpoint), headers: headers, body: body)
            .timeout(timeout ?? cfg.timeout);
        final code = response.statusCode;
        if (code < 200 || code >= 300) {
          final kind = _kindForStatus(code);
          final error = ModelException(
            kind,
            'HTTP $code',
            statusCode: code,
          );
          if (kind.retryable && attempt < limit) {
            await _backoff(attempt);
            continue;
          }
          throw error;
        }
        return _parseResponse(response.bodyBytes, attempt);
      } on ModelException {
        rethrow;
      } on TimeoutException {
        final error = const ModelException(
          ModelErrorKind.timeout,
          '请求超时，未收到模型响应。',
        );
        if (attempt < limit) {
          await _backoff(attempt);
          continue;
        }
        throw error;
      } on SocketException {
        final error = const ModelException(
          ModelErrorKind.network,
          '无法连接模型服务。',
        );
        if (attempt < limit) {
          await _backoff(attempt);
          continue;
        }
        throw error;
      } on http.ClientException {
        final error = const ModelException(
          ModelErrorKind.network,
          'HTTP 客户端连接失败。',
        );
        if (attempt < limit) {
          await _backoff(attempt);
          continue;
        }
        throw error;
      } catch (_) {
        // 不把原始异常文本写进错误信息，避免密钥或响应体泄漏。
        throw const ModelException(
          ModelErrorKind.unknown,
          '请求未完成，已做安全化处理。',
        );
      }
    }
    throw const ModelException(
      ModelErrorKind.unknown,
      '请求未能完成。',
    );
  }

  /// 真正请求一次模型，用于配置页的「连接测试」。
  Future<ConnectionTestResult> testConnection() async {
    final sw = Stopwatch()..start();
    try {
      final reply = await chat(
        system: 'You are a connectivity probe. Reply with exactly: OK',
        user: 'Reply with exactly: OK',
        maxTokens: 16,
        maxRetriesOverride: 0,
      );
      sw.stop();
      final cfg = await config.load();
      return ConnectionTestResult(
        ok: true,
        message: '已成功调用模型 ${cfg.model}，连接可用。',
        echo: _echo(reply.text),
        latencyMs: sw.elapsedMilliseconds,
      );
    } on ModelException catch (e) {
      sw.stop();
      return ConnectionTestResult(
        ok: false,
        message: e.userMessage,
        errorKind: e.kind,
        statusCode: e.statusCode,
        latencyMs: sw.elapsedMilliseconds,
      );
    }
  }

  ModelReply _parseResponse(List<int> bytes, int attempts) {
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '响应不是合法 JSON。',
      );
    }
    if (decoded is! Map) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '响应根节点不是对象。',
      );
    }
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '响应缺少 choices[0]。',
      );
    }
    final message = (choices.first as Map)['message'];
    if (message is! Map) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '响应缺少 message。',
      );
    }
    final content = message['content'];
    String text;
    if (content is String) {
      text = content;
    } else if (content is List) {
      text = content
          .map((e) => e is Map ? (e['text'] ?? '').toString() : e.toString())
          .join();
    } else {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        'message.content 类型无效。',
      );
    }
    if (text.trim().isEmpty) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '模型返回了空内容。',
      );
    }
    final usage = decoded['usage'];
    int promptTokens = 0;
    int completionTokens = 0;
    int totalTokens = 0;
    if (usage is Map) {
      promptTokens = _asInt(usage['prompt_tokens']);
      completionTokens = _asInt(usage['completion_tokens']);
      totalTokens = _asInt(usage['total_tokens']);
    }
    if (totalTokens == 0) totalTokens = promptTokens + completionTokens;
    return ModelReply(
      text: text.trim(),
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      totalTokens: totalTokens,
      attempts: attempts,
      responseModel: decoded['model']?.toString(),
    );
  }

  Future<void> _backoff(int attempt) async {
    if (_retryDelay == Duration.zero) return;
    await Future<void>.delayed(_retryDelay * attempt);
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}

ModelErrorKind _kindForStatus(int code) => switch (code) {
  401 => ModelErrorKind.unauthorized,
  403 => ModelErrorKind.forbidden,
  429 => ModelErrorKind.rateLimited,
  >= 500 => ModelErrorKind.server,
  _ => ModelErrorKind.unknown,
};

int _asInt(Object? value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;

String _echo(String text) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return clean.length <= 80 ? clean : '${clean.substring(0, 80)}…';
}
