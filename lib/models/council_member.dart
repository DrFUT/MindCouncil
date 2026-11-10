/// 议员视觉状态（与本地像素素材一一对应）。
enum MemberVisualState {
  idle,
  thinking,
  speaking,
  agreeing,
  disagreeing,
  warning,
  sleeping,
}

extension MemberVisualStateX on MemberVisualState {
  String get assetSuffix => name;

  String get label => switch (this) {
    MemberVisualState.idle => '待机',
    MemberVisualState.thinking => '思考',
    MemberVisualState.speaking => '发言',
    MemberVisualState.agreeing => '赞同',
    MemberVisualState.disagreeing => '反对',
    MemberVisualState.warning => '警示',
    MemberVisualState.sleeping => '休眠',
  };
}

MemberVisualState visualStateFromId(String? id) {
  for (final s in MemberVisualState.values) {
    if (s.name == id) return s;
  }
  return MemberVisualState.idle;
}

/// 常设议员 / 主脑核心 / 用户自定义议员。
///
/// 名单不是硬编码的系统结构：可改名、改人格、改领域、改思维倾向、暂停与恢复，
/// 并支持新增自定义议员。所有变更都会持久化。
class CouncilMember {
  CouncilMember({
    required this.id,
    required this.name,
    required this.role,
    required this.domains,
    required this.personality,
    required this.thinkingBias,
    required this.currentStatus,
    required this.artId,
    this.visualState = MemberVisualState.idle,
    this.active = true,
    this.isCore = false,
    this.isCustom = false,
    this.modelProvider = '未配置（占位）',
    this.modelName = '未配置（占位）',
    this.memorySummary = '',
    this.historyQuotes = const [],
    this.analysisMethod = '',
    this.riskPreference = '',
    this.speakingStyle = '',
    this.permissionBoundary = '',
  });

  final String id;
  String name;
  String role;
  List<String> domains;
  String personality;
  String thinkingBias;
  String currentStatus;
  MemberVisualState visualState;
  bool active;
  final bool isCore;
  final bool isCustom;

  /// 模型配置占位：仅本地保存，不触发任何 API 调用。
  String modelProvider;
  String modelName;

  String memorySummary;
  List<String> historyQuotes;

  /// v0.2.0 真实 AI 议员人格的四个可编辑维度（提示词会动态读取）。
  String analysisMethod;
  String riskPreference;
  String speakingStyle;
  String permissionBoundary;

  /// 资产 id，对应 assets/mindlings/{artId}_{state}.png。
  final String artId;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'role': role,
    'domains': domains,
    'personality': personality,
    'thinkingBias': thinkingBias,
    'currentStatus': currentStatus,
    'visualState': visualState.name,
    'active': active,
    'isCore': isCore,
    'isCustom': isCustom,
    'modelProvider': modelProvider,
    'modelName': modelName,
    'memorySummary': memorySummary,
    'historyQuotes': historyQuotes,
    'analysisMethod': analysisMethod,
    'riskPreference': riskPreference,
    'speakingStyle': speakingStyle,
    'permissionBoundary': permissionBoundary,
    'artId': artId,
  };

  factory CouncilMember.fromJson(Map<String, dynamic> json) => CouncilMember(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '未命名议员',
    role: json['role'] as String? ?? '议员',
    domains: _stringList(json['domains']),
    personality: json['personality'] as String? ?? '',
    thinkingBias: json['thinkingBias'] as String? ?? '',
    currentStatus: json['currentStatus'] as String? ?? '待机',
    artId: json['artId'] as String? ?? 'expert',
    visualState: visualStateFromId(json['visualState'] as String?),
    active: json['active'] as bool? ?? true,
    isCore: json['isCore'] as bool? ?? false,
    isCustom: json['isCustom'] as bool? ?? false,
    modelProvider: json['modelProvider'] as String? ?? '未配置（占位）',
    modelName: json['modelName'] as String? ?? '未配置（占位）',
    memorySummary: json['memorySummary'] as String? ?? '',
    historyQuotes: _stringList(json['historyQuotes']),
    analysisMethod: json['analysisMethod'] as String? ?? '',
    riskPreference: json['riskPreference'] as String? ?? '',
    speakingStyle: json['speakingStyle'] as String? ?? '',
    permissionBoundary: json['permissionBoundary'] as String? ?? '',
  );

  CouncilMember copy() => CouncilMember.fromJson(toJson());
}

List<String> _stringList(Object? value) {
  if (value is List) {
    return value.map((e) => e.toString()).toList();
  }
  return <String>[];
}
