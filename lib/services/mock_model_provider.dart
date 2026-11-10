import 'package:mind_council/services/interfaces.dart';

/// 模型供应商的 Mock 实现。
///
/// 明确声明 isRealAi = false；complete() 直接抛错，杜绝「看起来像真 AI」
/// 的假调用。议员详情页的模型配置只是本地保存的占位字段。
class MockModelProvider implements ModelProvider {
  @override
  String get displayName => '本地脚本（Mock · 未接入真实模型）';

  @override
  bool get isRealAi => false;

  @override
  List<ModelOption> availableModels() => const <ModelOption>[
    ModelOption(id: 'mock-script', name: '本地脚本（当前）', note: '离线模拟议事，不调用任何模型。'),
    ModelOption(
      id: 'openai-compatible',
      name: 'OpenAI-compatible（占位）',
      note: '需在正式版配置 baseUrl / apiKey / model，本版本不发起请求。',
    ),
    ModelOption(id: 'local-llm', name: '本地模型（占位）', note: '预留端侧推理接口，本版本未实现。'),
    ModelOption(
      id: 'multi-vendor-router',
      name: '多供应商路由（占位）',
      note: '预留按议员分配不同供应商的能力，本版本未实现。',
    ),
  ];

  @override
  Future<String> complete(String prompt) async {
    throw UnimplementedError(
      'Mind Council 原型未接入真实模型。请实现 ModelProvider（例如 '
      'OpenAiCompatibleModelProvider）并在注入点替换 MockModelProvider。',
    );
  }
}
