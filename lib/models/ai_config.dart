/// v0.2.0 真实 AI 配置与模型调用基础类型。
///
/// 安全约定：本文件内所有 `toJson` / `toString` 都**不得**输出 API Key。
/// 密钥只通过 `SecureKeyValueStore` 写入 Android 安全存储，绝不进入
/// AppState JSON、会议记录、日志或异常文本。

/// 议事引擎：本地脚本模拟 / 真实大模型。
enum AiEngineMode { simulation, realAi }

extension AiEngineModeX on AiEngineMode {
  String get label => switch (this) {
    AiEngineMode.simulation => '模拟议事',
    AiEngineMode.realAi => '真实 AI 议事',
  };

  String get description => switch (this) {
    AiEngineMode.simulation => '离线脚本，不发起任何网络请求，不消耗 Token。',
    AiEngineMode.realAi => '调用你配置的 OpenAI-compatible 模型生成议事内容。',
  };
}

AiEngineMode engineModeFromId(String? id) {
  for (final m in AiEngineMode.values) {
    if (m.name == id) return m;
  }
  return AiEngineMode.simulation;
}

/// 模型错误分类。面向用户的文案统一由 provider 生成，不含密钥与响应体。
enum ModelErrorKind {
  notConfigured,
  network,
  unauthorized,
  forbidden,
  rateLimited,
  timeout,
  invalidResponse,
  server,
  budgetExceeded,
  cancelled,
  unknown,
}

extension ModelErrorKindX on ModelErrorKind {
  String get label => switch (this) {
    ModelErrorKind.notConfigured => '尚未配置',
    ModelErrorKind.network => '网络错误',
    ModelErrorKind.unauthorized => '认证失败（401）',
    ModelErrorKind.forbidden => '权限不足（403）',
    ModelErrorKind.rateLimited => '请求过于频繁（429）',
    ModelErrorKind.timeout => '请求超时',
    ModelErrorKind.invalidResponse => '响应格式无效',
    ModelErrorKind.server => '服务端错误',
    ModelErrorKind.budgetExceeded => '已达调用预算',
    ModelErrorKind.cancelled => '已取消',
    ModelErrorKind.unknown => '未知错误',
  };

  String get hint => switch (this) {
    ModelErrorKind.notConfigured => '请先在「模型配置」中填写 Base URL、API Key 与模型名称。',
    ModelErrorKind.network => '无法连接模型服务，请检查网络、Base URL 与代理设置。',
    ModelErrorKind.unauthorized => 'API Key 无效或已过期，请重新填写并保存。',
    ModelErrorKind.forbidden => '该 Key 没有访问此模型或接口的权限。',
    ModelErrorKind.rateLimited => '服务限流，请稍后再试；原型已限制自动重试次数。',
    ModelErrorKind.timeout => '模型在设定时间内没有响应，可在配置页调整超时。',
    ModelErrorKind.invalidResponse => '服务返回的内容不是可解析的 chat/completions 响应。',
    ModelErrorKind.server => '模型服务端暂时不可用，请稍后再试。',
    ModelErrorKind.budgetExceeded => '已达到本次议事的调用次数 / Token / 时间预算，会议按失败记录，不会伪装成功。',
    ModelErrorKind.cancelled => '本次议事已被用户取消。',
    ModelErrorKind.unknown => '请求未完成，请检查配置后重试。',
  };

  /// 只有这些类型允许自动重试；401 / 403 / 无效响应重试没有意义。
  bool get retryable => switch (this) {
    ModelErrorKind.network ||
    ModelErrorKind.timeout ||
    ModelErrorKind.rateLimited ||
    ModelErrorKind.server => true,
    _ => false,
  };
}

/// 统一的模型调用异常。`message` 是安全文案，不含密钥、请求头或响应体。
class ModelException implements Exception {
  const ModelException(this.kind, this.message, {this.statusCode});

  final ModelErrorKind kind;
  final String message;
  final int? statusCode;

  String get userMessage => '${kind.label}：${kind.hint}';

  @override
  String toString() => 'ModelException(${kind.name}, status=$statusCode): $message';
}

/// 一次成功的模型回复，含用量与实际 HTTP 请求次数（重试也计入）。
class ModelReply {
  const ModelReply({
    required this.text,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
    this.attempts = 1,
    this.responseModel,
  });

  final String text;
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int attempts;
  final String? responseModel;
}

/// 连接测试结果。必须来自一次真实模型请求，不允许用模拟结果伪装成功。
class ConnectionTestResult {
  const ConnectionTestResult({
    required this.ok,
    required this.message,
    this.echo,
    this.statusCode,
    this.errorKind,
    this.latencyMs = 0,
  });

  final bool ok;
  final String message;
  final String? echo;
  final int? statusCode;
  final ModelErrorKind? errorKind;
  final int latencyMs;
}

/// 单次议事的调用 / Token / 时间预算。
class RunBudget {
  const RunBudget({
    required this.maxModelCalls,
    required this.maxTokens,
    required this.perCallTimeout,
    required this.totalTimeout,
    this.maxRetries = 2,
  });

  final int maxModelCalls;
  final int maxTokens;
  final Duration perCallTimeout;
  final Duration totalTimeout;
  final int maxRetries;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'maxModelCalls': maxModelCalls,
    'maxTokens': maxTokens,
    'perCallTimeoutSeconds': perCallTimeout.inSeconds,
    'totalTimeoutSeconds': totalTimeout.inSeconds,
    'maxRetries': maxRetries,
  };

  factory RunBudget.fromJson(Map<String, dynamic> json) => RunBudget(
    maxModelCalls: json['maxModelCalls'] as int? ?? 12,
    maxTokens: json['maxTokens'] as int? ?? 16000,
    perCallTimeout: Duration(
      seconds: json['perCallTimeoutSeconds'] as int? ?? 45,
    ),
    totalTimeout: Duration(
      seconds: json['totalTimeoutSeconds'] as int? ?? 300,
    ),
    maxRetries: json['maxRetries'] as int? ?? 2,
  );
}

/// 非敏感的模型配置。API Key 不在此对象中，也不在其 toJson 结果里。
class AiConfig {
  const AiConfig({
    this.baseUrl = '',
    this.model = '',
    this.providerLabel = 'OpenAI-compatible',
    this.hasApiKey = false,
    this.requestTimeoutSeconds = 45,
    this.updatedAt,
  });

  final String baseUrl;
  final String model;
  final String providerLabel;
  final bool hasApiKey;
  final int requestTimeoutSeconds;
  final DateTime? updatedAt;

  bool get isComplete =>
      baseUrl.trim().isNotEmpty && model.trim().isNotEmpty && hasApiKey;

  /// 只保留 host 用于会议记录展示，避免完整 URL 中的 query / 路径参数外泄。
  String get safeHost {
    final uri = Uri.tryParse(baseUrl.trim());
    return uri == null || uri.host.isEmpty ? '自定义地址' : uri.host;
  }

  Duration get timeout => Duration(seconds: requestTimeoutSeconds.clamp(5, 180));

  AiConfig copyWith({
    String? baseUrl,
    String? model,
    String? providerLabel,
    bool? hasApiKey,
    int? requestTimeoutSeconds,
    DateTime? updatedAt,
  }) => AiConfig(
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    providerLabel: providerLabel ?? this.providerLabel,
    hasApiKey: hasApiKey ?? this.hasApiKey,
    requestTimeoutSeconds:
        requestTimeoutSeconds ?? this.requestTimeoutSeconds,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// 明确不包含任何密钥字段。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'baseUrl': baseUrl,
    'model': model,
    'providerLabel': providerLabel,
    'requestTimeoutSeconds': requestTimeoutSeconds,
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory AiConfig.fromJson(Map<String, dynamic> json) => AiConfig(
    baseUrl: json['baseUrl'] as String? ?? '',
    model: json['model'] as String? ?? '',
    providerLabel:
        json['providerLabel'] as String? ?? 'OpenAI-compatible',
    requestTimeoutSeconds:
        json['requestTimeoutSeconds'] as int? ?? 45,
    updatedAt: json['updatedAt'] == null
        ? null
        : DateTime.tryParse(json['updatedAt'] as String? ?? ''),
  );
}
